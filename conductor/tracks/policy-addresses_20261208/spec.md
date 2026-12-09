# Track specification: The log address and the feed addresses taken from the policy file

## Overview

**Track ID:** policy-addresses_20261208
**Type:** feature
**Priority:** medium (the second of the small steps of RFC 0003; nothing waits on a clock)
**Created:** 2026-12-08
**Author:** the owner, drafted by the agent
**Spec source:** `.specs/dhc-catalogue-mvp/tasks.md` task 21.3 (task group 21, the declared home finished); Req 7.13, added by this track's pull request, 7.7 and 7.10 as amended by it, 7.11 (the ledger) and 7.12 (the schema); design.md's policy-file paragraph as amended here; [RFC 0003](../../../docs/decisions/rfc-0003-configuration.md), "What should be settable and is not", items 3 and 4, and its proposal's step 2

### Description

`catalogue-policy.yaml` says of itself "Every value here is a fork switch". For five addresses that is not true today. The file lists four feeds, and the comment above them says "nothing reads an address from here, each is a copy". The transparency log, the public record every signature is entered in, is declared nowhere.

| Address | Where the code holds it today | In the policy file today |
| --- | --- | --- |
| The transparency log, `https://rekor.sigstore.dev` | a default in `scripts/reattest.sh` (line 87), text in `scripts/render-verification.sh` (line 117) and from there four times in `policies/verify-catalogue-images.yaml` | nowhere |
| The CISA KEV catalogue | `triage.kev_feed`, read through `triage-policy.sh kev-feed` | `feeds.cisa-kev`, an alias of that key: already read |
| The EPSS API of FIRST.org | text in `scripts/epss-lookup.sh` (line 40) | `feeds.first-epss`, a copy |
| Trivy's database | `TRIVY_DB_REPOSITORY` in the `env:` block of `build.yml` (line 53) and of `rescan.yml` (line 60) | `feeds.trivy-db`, a copy |
| Grype's database | grype's built-in default; no workflow sets it | `feeds.grype-db`, a copy |

What goes wrong: a fork that mirrors the Trivy database edits `feeds.trivy-db`, reads "fork switch" and believes it done. Both workflows keep pulling from ghcr.io and nothing fails. A fork that edits one workflow and forgets the other scans with two databases, and nothing fails either.

This track takes each address from the file by the cheapest mechanism that already exists (RFC 0003, option B). A script reads its address and keeps no default. A scanner that is told its database through a workflow's `env:` block keeps that line, because GitHub reads it as written, and the lint of Req 7.10 holds it equal to the declaration, the way it holds a schedule.

### What the log's address sets, and what it does not

- **It sets** the log address of every attestor in the rendered admission policy, and the log `reattest.sh` asks whether a replaced entry is still retained.
- **It does not set** the log cosign itself signs to and verifies against. No cosign call in this repository names a log; cosign takes it from its own configuration. This track leaves that as it is, for two measured reasons. The flag that would carry the address, `--rekor-url`, exists in cosign 2.6.5 (the pin) and is gone in cosign 3.1.2, where the services come from a signing config. And a fork with a private Sigstore changes a trust root, a certificate authority and a log together: one address does not move it.
- **So** the key's comment in the policy file says both: what reads it, and what else a private Sigstore changes. Whether cosign's calls should follow the key is the owner's call (open question 2).

### Background

The owner asked on 2026-12-06 for every value that can be set in this repository and for what is missing. RFC 0003 answered with eight items; the third is the transparency log and the fourth the feed addresses, and its proposal orders them second. On 2026-12-07 the owner decided that the small steps land in this repository. The first, a schema for the policy file, merged on 2026-12-08 (#494, task 21.2); this track builds on it: every key it adds gets its schema line.

The `feeds` section itself is from finding F36 of the requirements check (the owner's decision of 2026-11-29): a declared list of what the catalogue reads at run time, with `scripts/lint-trust-table.sh` holding that each name has its row in the manual's trust-boundary table. That list and that lint stay.

### The state on 2026-12-08

Measured at main d247b73.

- `scripts/reattest.sh` line 87: `REKOR="${REATTEST_REKOR:-https://rekor.sigstore.dev}"`, used once, at line 347, for the lookup `<log>/api/v1/log/entries?logIndex=<n>` after a replacement. The name `REATTEST_REKOR` stands in that line and in RFC 0003 only: no workflow and no suite sets it.
- `scripts/render-verification.sh` line 117 writes `url: https://rekor.sigstore.dev` for each keyless attestor.
- `scripts/epss-lookup.sh` line 40: `EPSS_URL="https://api.first.org/data/v1/epss"`. Its call line in `rescan.yml` is held as text by `scripts/lint-rescan-reads.sh` (rule R7), so the script's arguments are not free to change.
- Seven workflows; two carry an `env:` block at their top level, `build.yml` and `rescan.yml`, each with the one entry `TRIVY_DB_REPOSITORY: ghcr.io/aquasecurity/trivy-db:2`. `scripts/fill-scanner-db.sh` reads that variable and refuses when it is unset (Req 6.55).
- grype 0.122.1 (the pin, installed with `scripts/install-scanners.sh`): `grype config --load` shows `update-url: 'https://grype.anchore.io/databases'`, and with `GRYPE_DB_UPDATE_URL` set it shows that value. No workflow sets the variable.
- cosign 2.6.5 (the pin, installed with `scripts/install-tool.sh`): `sign`, `attest`, `verify` and `verify-attestation` each have `--rekor-url`, default `https://rekor.sigstore.dev`. cosign 3.1.2 (the devcontainer's): none of the four has the flag; `sign` has `--signing-config` and `--use-signing-config=true`.
- The schema of task 21.2: `feeds` is a map keyed by data with one rule for every address (an `https://` address or an image reference); `verification` has no `rekor`; a workflow's declaration has no `env`.
- Not measured: whether any scan fetches Trivy's Java database. Trivy 0.77.0 names a second database, `trivy-java-db`, whose default is `mirror.gcr.io` first; no workflow sets it and `feeds` does not list it. Out of this track; named for the owner in the pull request.

## Functional requirements (EARS)

Each requirement is one EARS statement that passes the repository's validator (`node .claude/skills/ears-notation/scripts/ears-validator.js`, run over the statements in its acceptance-criteria shape); the notes beneath it carry the detail the statement binds.

### FR-1: The log's address declared (Req 7.7, 7.12)

THE Repository SHALL declare its transparency log's address as `verification.rekor` in `catalogue-policy.yaml`, an `https://` address that its schema requires.

Notes: beside `verification.issuer`, the other half of what a keyless verification names. The key's comment says what reads it and what it does not set (cosign's own calls). The name is the RFC's; Kyverno and cosign both call the service by this name.

**Acceptance criteria:**

- [ ] `scripts/lint-policy-schema.sh .` green with the key; the suite: a copy without the key fails naming `verification.rekor`, and one whose address is not `https://` fails naming it

### FR-2: The admission policy rendered with the declared log (Req 7.13, 7.8)

WHEN `scripts/render-verification.sh` renders `policies/verify-catalogue-images.yaml` THE Repository SHALL write `verification.rekor` as every attestor's log address.

Notes: the text at line 117 becomes the declared value. On this repository the rendering stays byte for byte, which `--check` proves without a rendered file being touched. From then on the drift check of Req 7.9 holds the address: the policy file changed without its rendering fails naming the artifact.

**Acceptance criteria:**

- [ ] The suite: a sandbox whose policy file declares another log renders that address for every attestor and the public one nowhere
- [ ] `scripts/render-verification.sh --check .` green on this repository; the diff touches no file under `policies/`

### FR-3: The retention lookup asks the declared log (Req 7.13)

WHEN `scripts/reattest.sh` looks up a replaced attestation's log entry THE Repository SHALL send that request to its declared log, `verification.rekor`.

Notes: the variable `REATTEST_REKOR` and its default leave the script. Nothing sets it today, so no caller changes. The script already reads `verification.issuer` and the roles from the same file.

**Acceptance criteria:**

- [ ] The suite: with another log declared, the lookup's request goes there; a set `REATTEST_REKOR` changes nothing

### FR-4: The EPSS lookup asks the declared address (Req 7.13)

WHEN `scripts/epss-lookup.sh` asks for scores THE Repository SHALL send that request to its declared address, `feeds.first-epss`.

Notes: the script reads the policy file of the repository it sits in and gets no new argument, because its call line in `rescan.yml` is held as text by `lint-rescan-reads.sh`. Its suite copies the script into a sandbox repository beside a policy file of the suite's own.

**Acceptance criteria:**

- [ ] The suite: with another address declared, the one request goes there, with the same query

### FR-5: No default (Req 7.13)

IF `catalogue-policy.yaml` declares no address under `verification.rekor` or under `feeds.first-epss` THEN THE script that reads that key SHALL stop with exit 2 naming that key and SHALL send no request and write no artifact.

Notes: the readers' rule since task 10.1: a gate that reads a default instead of a declared value has stopped being declared. Per script: the renderer stops before any artifact is written, as it does for its other holes; `reattest.sh` stops with its other unusable inputs, before anything is attested; `epss-lookup.sh` stops with exit 2 and not 3, because 3 means "the lookup failed, go on without scores" and a hole in the policy file is not that. The rescan's enrich step already fails on every code but 0 and 3. An empty value is the same refusal as a missing key, and so is a missing policy file for `epss-lookup.sh`, which read none until now; the other two keep the refusal they have for a missing file. Each message names the key and Req 7.13.

**Acceptance criteria:**

- [ ] The three suites: a policy file without the key gives exit 2, the key's dotted name and `Req 7.13` in the output, no request to the stub and no artifact written or changed

### FR-6: A workflow's environment values held to the declaration (Req 7.10 as amended)

IF a workflow's top-level `env:` block differs from what `catalogue-policy.yaml` declares for that workflow THEN THE CI Pipeline SHALL fail validation naming that workflow and that variable.

Notes: `workflows.<file>.env`, a map of variable name to value; absent means none. Both directions, as for a dispatch input since task 16.8: a variable the workflow carries and the declaration lacks, a variable declared that the workflow lacks, and a value that differs. `scripts/lint-workflow-policy.sh` gains the comparison; its message cites Req 7.10 like its others.

**Acceptance criteria:**

- [ ] The suite: each of the three faults fails with exit 1 naming the workflow file and the variable; a workflow without the block and without a declared `env` passes, as five of the seven are today

### FR-7: A declared variable set in one place (Req 7.10 as amended)

IF a workflow sets a variable its declaration names in a job's or a step's `env:` block, or assigns it in a step's `run:` text, THEN THE CI Pipeline SHALL fail validation naming that job or step.

Notes: a lower block overrides the top-level value for its job in silence, so the declared value would be held equal and not used. The lint reads workflow files only: a script under `scripts/` that assigns the variable itself is outside it (risk table).

**Acceptance criteria:**

- [ ] The suite: the declared variable in a job's `env:`, in a step's `env:` and as `NAME=` in a `run:` text each fail naming the job or the step

### FR-8: The two scanner databases declared once (Req 7.7, 7.10)

THE Repository SHALL declare `TRIVY_DB_REPOSITORY` and `GRYPE_DB_UPDATE_URL` under `workflows.build.yml.env` and `workflows.rescan.yml.env`, each as an alias of its feed's address under `feeds`.

Notes: the YAML anchor way the file already uses for `release.schedule` and `triage.kev_feed`: the address is written once, at `feeds.trivy-db` and `feeds.grype-db`, and the four declarations repeat it by alias. `TRIVY_DB_REPOSITORY` keeps its value, so no scan changes. `GRYPE_DB_UPDATE_URL` is new in both workflows and sets what grype uses by default, so no scan changes either; from then on the declared value is the one grype is told (open question 3). Each workflow's comment above its block says where the value's home is.

**Acceptance criteria:**

- [ ] `scripts/lint-workflow-policy.sh .`, `scripts/lint-policy-schema.sh .`, `scripts/lint-rescan-reads.sh` and `yamllint` green on this repository
- [ ] `TRIVY_DB_REPOSITORY` has the value in both workflows that it has on main

### FR-9: The feeds and a workflow's `env` named in the schema (Req 7.12)

THE Repository SHALL name its four feeds as fixed keys in `catalogue-policy.schema.yaml`, each with its own pattern, and SHALL describe a workflow's `env` there as a map of variable names to text.

Notes: this changes one decision of task 21.2, where `feeds` is a map keyed by data. From this track on a script asks for `feeds.first-epss` by name, so a missing or misspelled feed must fail on the pull request and not at the next rescan; `triage.resolved_labels` went the same way for the same reason. The cost: a fifth feed needs one schema line, as every other new key does. One assertion of `scripts/lint-policy-schema_test.sh` turns around with it: the guard "a fifth feed passes" becomes "a fifth feed without its schema line fails by name" (open question 4).

**Acceptance criteria:**

- [ ] The suite: a copy without `first-epss` fails naming `feeds.first-epss`; a workflow whose `env` holds a list fails by its path; a workflow with a well-formed `env` passes

### FR-10: The live exercise and its record (Req 7.11)

THE Repository SHALL record two live refusals on its task 21.3 pull request, each restored by its next commit: `feeds.trivy-db` changed in `catalogue-policy.yaml` alone, refused by its workflow policy lint naming `TRIVY_DB_REPOSITORY`, and `verification.rekor` changed without its rendering, refused by its drift check naming that rendered policy.

Notes: the precedent is 7.12, drilled on #494 before it merged. Ledger row 7.13 goes to `exercised` on the second refusal and row 7.10 gains its environment half with the first; one `triage/LOG.md` entry names the runs. The two run-time reads, the EPSS lookup and the retention lookup, have no live run on a pull request, because the rescan runs on main only: the row says so, and the first scheduled rescan after the merge is read and noted with the next small step's first pull request.

**Acceptance criteria:**

- [ ] `scripts/lint-live-evidence.sh .` and `scripts/lint-log-anchors.sh all .` green with both rows changed
- [ ] Each red run's id and its line naming the value are in the LOG entry

### FR-11: Named where a reader meets it (Req 7.1, 7.4, 9.21)

THE Repository SHALL name each address's declaration and its reader in `catalogue-policy.yaml`'s comments, in `docs/user-manual.md`, in `docs/lanes.md` and in both workflows' comments above their `env:` block.

Notes: the comment above `feeds` stops saying "nothing reads an address from here" and names the reader of each entry. The manual: the trust-boundary rows of the log and of the four feeds, the script rows of the three scripts and of the workflow policy lint, the passage on what a fork edits. `docs/lanes.md`: the rows that name the lint's step and the EPSS lookup.

**Acceptance criteria:**

- [ ] `scripts/lint-conventions.sh`, `scripts/lint-trust-table.sh` and the link check green; no em-dashes added

### FR-12: What stays as it is (Req 7.7, 2.23)

THE Repository SHALL keep every cosign call, every file under `policies/`, `triage.kev_feed` with its alias `feeds.cisa-kev`, and `release-policy.sh`, `triage-policy.sh` and `definition-lib.sh` as they are on main.

Notes: the KEV feed is the one address already read. The three readers named are not touched; `lint-workflow-policy.sh` is the reader this track extends.

**Acceptance criteria:**

- [ ] The diff of the pull request shows none of them changed; every suite green

## Scope

### In scope

- `verification.rekor`, its two readers and their refusal (FR-1 to FR-3, FR-5)
- `feeds.first-epss` read by the EPSS lookup (FR-4, FR-5)
- A workflow's `env:` block declared and held, and the two database variables in it (FR-6 to FR-8)
- The schema lines for all of it (FR-1, FR-9)
- The live exercise, the ledger rows and the LOG entry (FR-10); the documents (FR-11)

### Out of scope

- cosign's own choice of log, and anything else a private Sigstore needs (open question 2)
- Trivy's Java database, which no entry of `feeds` names
- Job-level and step-level `env:` blocks as declared values: only a variable declared at the top level is looked for there (FR-7)
- The other small steps: the registry host, `runs-on`, a record per product, the `smoke` kind (tasks 21.4 to 21.6 and 17.5, each its own track)
- The six findings in existing scripts that #494 listed for the owner

## Dependencies

| Dependency | Type | Status | Notes |
| --- | --- | --- | --- |
| The spec amendment: 7.7 and 7.10 amended, 7.13 added | spec | in this pull request | The criteria, the ledger row, the task entry |
| The schema of task 21.2 | code | merged (#494) | Every new key needs its schema line in the same pull request |
| grype 0.122.1 reading `GRYPE_DB_UPDATE_URL` | tool | measured 2026-12-08 | `grype config --load`; no download was made with the variable set |

## Risks

| Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- |
| The two run-time reads run live for the first time on main, in the first rescan after the merge | certain | a fault there fails that day's rescan at the enrich step or the re-attestation | The suites run the real scripts against a stub; the schema holds both keys present on every pull request; the owner can dispatch a rescan right after the merge and the session reads it |
| A pull request open at the merge adds a top-level `env:` entry to a workflow | low | validate fails on it by name until the entry is declared | Open pull requests that touch a workflow's `env:` block are listed in the second pull request's body |
| A later grype moves its default database address | low | the declared address pins the old one until someone edits it: grype's scan fails where it would have followed, and a portability block that is not written fails the three steps that need it (finding F33) | The failure names grype; the key's comment and the manual's trust row name the variable, so the cause is one line away. Open question 3 offers leaving grype's address to grype |
| A script under `scripts/` assigns a declared variable itself | low | the lint, which reads workflows, does not see it | Measured 2026-12-08: outside the suites no script assigns `TRIVY_DB_REPOSITORY`; `fill-scanner-db.sh` only reads it |
| A fork changes `verification.rekor` and expects cosign to follow | medium | its admission policy names a log its signatures are not in | The key's comment says what the key does not set, and the manual's trust row for Sigstore says what else a private instance changes |

## Open questions (the owner's calls)

Each is drafted to its recommendation; the pull request that carries this spec puts each with its options and costs.

- [x] (stood as drafted: the owner merged #498 on 2026-12-08 and named no other answer) 1. The scanner databases: held equal by the lint (drafted), or set at run time by a first step of each job?
- [x] (stood as drafted: the owner merged #498 on 2026-12-08 and named no other answer) 2. The log's address: the two places this repository holds it (drafted), or cosign's own calls too?
- [x] (stood as drafted: the owner merged #498 on 2026-12-08 and named no other answer) 3. Grype's database: told to grype from the declared value (drafted), or left as the one listed copy?
- [x] (stood as drafted: the owner merged #498 on 2026-12-08 and named no other answer) 4. The feeds in the schema: four named keys (drafted), or the map keyed by data kept?

## References

- `.specs/dhc-catalogue-mvp/requirements.md` Req 7.7, 7.10, 7.11, 7.12, 7.13; `.specs/dhc-catalogue-mvp/tasks.md` task group 21; `.specs/dhc-catalogue-mvp/design.md`, "Declared values live in one file"
- `scripts/reattest.sh`, `scripts/render-verification.sh`, `scripts/epss-lookup.sh`, `scripts/lint-workflow-policy.sh`, each with its suite; `scripts/fill-scanner-db.sh`; `scripts/lint-trust-table.sh`; `scripts/lint-rescan-reads.sh`
- `catalogue-policy.yaml`, sections `verification`, `feeds` and `workflows`; `catalogue-policy.schema.yaml`
- `.github/workflows/build.yml` and `.github/workflows/rescan.yml`, the `env:` block of each
- `conductor/workflow.md`, principle 5: every check fails by name citing its criterion
- `docs/live-evidence.md` rows 7.10 and 7.13; row 7.12 for the drill's precedent
- [RFC 0003](../../../docs/decisions/rfc-0003-configuration.md): "What should be settable and is not", items 3 and 4; option B
