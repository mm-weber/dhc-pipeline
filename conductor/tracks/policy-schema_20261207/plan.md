# Implementation plan: The policy file held to a schema

**Track ID:** policy-schema_20261207
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-07
**Status:** [~] phase 1 in progress (phase 0 in #492, merged 2026-12-07 as 29557ee)

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the spec amendment (7.12 added, its ledger row awaiting, task group 21) and the track; the owner confirms by merging. Phase 1 is one pull request built by TDD: the script and the schema grow together, one slice per section of the policy file, then the validate steps, the documents, the live exercise on the pull request itself and its record. The track's closing ticks ride with the next small step's phase 0 pull request, so no pull request exists for ticks alone.

The orchestrator never implements (conductor/workflow.md, principle 3). For each slice it dispatches a RED agent, which writes exactly one failing case in `scripts/lint-policy-schema_test.sh`, runs it and reports the failure reason, and then a GREEN agent, which makes that case pass with the smallest change to `scripts/lint-policy-schema.sh` or `catalogue-policy.schema.yaml` and runs the whole suite. The orchestrator reviews the diff, runs the suite and the script against this repository itself, and commits, signed.

## Phase 0: the spec amendment and the track (this pull request)

Worktree `policy-schema` from main ad25be4.

### Tasks

- [x] **0.1 The amendment** (Req 7.12): requirements.md gains 7.12 and its amendment sentence; design.md's policy-file paragraph names the schema, what it leaves to the readers and what was rejected, and gains one error-handling row; tasks.md gains group 21 (21.1 and 21.2 for this track, 21.3 to 21.6 unscheduled) and its coverage; the ledger gains row 7.12, unexercised, awaiting the drill commit of task 21.2
- [x] **0.2 The track**: this folder, `conductor/tracks.md`, `conductor/index.md`. `tasks/todo.md` is left alone: another session keeps the program state there
- [x] **0.3 The pull request**: title `conductor: track policy-schema_20261207, a schema for the policy file (Req 7.12; task 21.1)`, a TL;DR; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] (2026-12-07, #492 merged as 29557ee) The nine FR statements and criterion 7.12 pass the EARS validator in its acceptance-criteria shape; `scripts/lint-live-evidence.sh .` green after the requirements change; the link check green over every tracked Markdown file; no em-dashes in the added lines; no closing keyword before an issue number

## Phase 1: the schema, its script, the check, the live exercise (one pull request)

Dependency: phase 0 merged. Worktree `policy-schema-check` from the new main (1786d88).

### Tasks (slices 1.1 to 1.9: RED agent, GREEN agent, orchestrator commit)

Each slice adds one case to the suite. A case copies this repository's `catalogue-policy.yaml` into a sandbox, applies one fault and asserts the exit code and the key's dotted path in the output. The assertions of one slice are one refusal shape.

- [x] **1.1 RED and GREEN: this repository's file passes, and a key the schema does not name at the top level fails by name** (FR-1, FR-2, FR-6) (red 54a9f2d, green c54f4b7): RED: the suite's first case runs `scripts/lint-policy-schema.sh` on the sandbox copy and expects exit 0 and the all-green line; a second assertion adds `extra_section: 1` and expects exit 1, `extra_section` and `Req 7.12` in an `::error file=catalogue-policy.yaml::` line. It fails because neither the script nor the schema exists. GREEN: the script (yamale called once, its violation lines turned into annotations) and a schema that names the eleven top-level keys and admits anything beneath them
- [x] **1.2 RED and GREEN: when yamale cannot judge, the script says so with exit 2** (FR-6) (red 59c540c, green 371b751): the schema absent from the root, then the policy file absent; each names what is missing. A refusal that reads as "no violations" would be a green check that checked nothing
- [x] **1.2b RED and GREEN: when yamale fails and names no violation, the script says so with exit 2** (FR-6; the spec's risk row on yamale's output) (red 795e3d1, green 55cb755): a policy file that does not parse, a schema yamale cannot read and yamale missing from PATH each give exit 2 and one annotation naming yamale; yamale's own words reach the log. Added on 2026-12-07, see the deviations log
- [x] **1.3 RED and GREEN: `release`, its keys** (FR-2, FR-3) (red 93295ad, green c88520d): `fail_close` in place of `fail_closed` fails naming `release.fail_close` as unexpected and `release.fail_closed` as missing. GREEN: the section's seven keys, values still open
- [x] **1.4 RED and GREEN: `release`, its values** (FR-4) (red 524bb27, green b270f1c): a provenance mode outside the three words, a publish policy outside the two, a cron of four fields and a platform without a slash each fail naming their key
- [x] **1.5 RED and GREEN: `triage`, its keys and its durations** (FR-2 to FR-4) (red 15b5bae, green 5207df6): `kev_cieling` fails by both paths; `kev_ceiling: 14` and `expiry_warning: two weeks` fail naming their key
- [x] **1.6 RED and GREEN: `triage`, its maps** (FR-5) (red db1e4b8, green 51b27e4): a ceiling keyed `HIHG` fails naming `triage.ceilings`; a resolved label with `colour` in place of `color` fails by its path; an added drill with an `https://` address passes
- [~] **1.7 RED and GREEN: `verification`** (FR-2 to FR-5): a misspelled key under `provenance.expectations`, a control reference without a digest, an identity that is no `https://` address and a role with an unknown field each fail naming their key
- [ ] **1.8 RED and GREEN: `workflows`** (FR-5): a workflow's declaration with `permisions`, a permission worded `admin` and a dispatch input with an unknown field each fail by their path; a workflow whose `schedule` is null passes, as four of the seven are today
- [ ] **1.9 RED and GREEN: the small sections** (FR-2 to FR-5): `active_set` holding a number, a `removed` entry without its repository, a proof of kind `smoke`, `compat_ceiling: 92`, a feed that is no address, a misspelled key under `consumers` and under `governance` each fail naming their key
- [ ] **1.10 The validate steps** (FR-6; orchestrator, the lints are the test): `validate.yml` gains the step `policy file schema (Req 7.12)` after the revocation record's step and the suite's step among the suites; `yamllint`, `scripts/lint-workflow-policy.sh .` and the step lints rehearsed
- [ ] **1.11 The documents** (FR-9): the conventions rule with its check, the manual's policy-file passage, the validation lane in `docs/lanes.md` (its graph's step and its table row, naming Req 7.12), `conductor/tech-stack.md`, the policy file's header sentence
- [ ] **1.12 The live exercise** (FR-8): the pull request opened as a draft; one commit misspells `kev_ceiling` in `catalogue-policy.yaml`; its validate run is read through the check run's annotations (red at the schema step, the annotation naming `triage.kev_cieling` and Req 7.12); the next commit restores the key and its run is green. Other steps of that run may be red too, because `triage-policy.sh` misses the key it reads: the entry says which
- [ ] **1.13 The record** (FR-8): ledger row 7.12 to `exercised`, induced by `pull request`, with both run ids; the LOG entry `## <date>: the policy file's schema refuses a misspelled key by name (task 21.2)`; `tasks.md` 21.1 and 21.2 ticked in the house shape
- [ ] **1.14 The pull request**: title `feat: a schema for the policy file, a misspelled key fails by name (Req 7.12; task 21.2)`, a TL;DR, the open pull requests that touch the policy file listed in the body; ready for review once 1.12's green run is in; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] `scripts/lint-policy-schema_test.sh` green; every suite green; `scripts/lint-policy-schema.sh .` prints its all-green line on this repository
- [ ] The diff touches no reader (FR-7): `release-policy.sh`, `triage-policy.sh`, `definition-lib.sh`, `lint-workflow-policy.sh` unchanged
- [ ] `yamllint catalogue-policy.schema.yaml catalogue-policy.yaml .github/workflows/validate.yml`; `scripts/lint-conventions.sh`; `scripts/lint-live-evidence.sh .`; `scripts/lint-log-anchors.sh all .`; the link check; the repository's lints as validate runs them, green
- [ ] The pull request's validate run green on its last commit; its build and e2e matrices skipped (no definition and no chart changed)

## Final verification

- [ ] FR-1 to FR-9 each have their evidence in the suite, the ledger, the LOG entry or this plan
- [ ] Two pull requests merged by squash; no drill branch left open
- [ ] The closing ticks (this plan, `conductor/tracks.md`, `metadata.json`, `conductor/index.md`) made in the next small step's phase 0 pull request, task 21.3's by the order of RFC 0003 unless the owner picks another

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-07 | 0.3 | Main was merged into the phase 0 branch before the owner's merge | #490 and #491 landed while #492 was open, and #490 changed the sentence of the ledger's closing paragraph that this track extends | Main's sentence kept with 7.12 at its end; the ledger lint, the log-anchor lint, the conventions lint and the link check run again on the merged tree, green |
| 2026-12-07 | 1.1 | Each slice is two commits, the failing case and then the change that passes it, where the plan says "orchestrator commit" | The shape of track kev-drill-input_20261023: the case is on record failing before the script exists | Kept for every slice; a slice's tick carries both hashes |
| 2026-12-07 | 1.1 | Assertion b also counts the lines that start with `::error` and wants exactly one | The plan asked for the key and the criterion in one annotation line; the script's contract is one line per violation, and this fault is the one place where exactly one violation is certain | Kept: a script that turned yamale's header lines into annotations would have passed the plan's wording |
| 2026-12-07 | 1.2 | The absent schema is tested with a schema of the same name in the parent directory and a relative root, and each exit 2 line must name the missing file alone | Measured in slice 1.1: yamale 6.1.0 searches the parent directories for a schema it is given by a relative name, so with `.` as root and no schema there it judged by an ancestor's file and the script printed its all-green line; a line naming both files would not tell which one is missing | Kept: the script looks for both files in the root itself before yamale runs |
| 2026-12-07 | 1.2b | One slice more than planned, between 1.2 and 1.3 | Slice 1.2 named two causes of "cannot judge"; FR-6's note names a third (yamale missing) and the spec's risk row a fourth kind (yamale fails without a line the script can read). Measured after slice 1.2: a policy file that does not parse, a schema yamale cannot read and yamale missing from PATH each ended in exit 1 without an annotation, the second without any output | Its own case, case 3, with three assertions of one shape |
| 2026-12-07 | 1.4 | Case 5 holds four assertions more than the plan's four: one per switch (`public`, `fail_closed`, `page`) holding a word that is no boolean, and one that a bare `off` for `release.provenance` passes | FR-4 names a value that is not of its key's type, and an untested key would stay open. The bare `off`: yamale's parser hands it over as the boolean false, so a list of the three words alone refuses the position `release-policy.sh` accepts and the manual gives for a fork | Kept. The `off` assertion is green before the values are typed; it was seen failing against a three-word list in a fake repository |
| 2026-12-07 | 1.4 | The schema refuses five spellings that `release-policy.sh` accepts: `report#x`, `off#x` and `true#x` (the reader takes `#` for a comment without a space before it), a switch continued on a more-indented line, and a key written twice | The reader takes the word from the first line's text; the schema gets what YAML read (`true#x` is a string, the second of two keys wins). Measured on 70 values; found while checking that no value the reader's header names is refused | Kept (the GREEN agent's option A): each is a file two readers would read differently, and the refusal names the key. The reader is not touched (FR-7); whether it should refuse them too is put to the owner in the pull request |
| 2026-12-07 | 1.5 | Case 6 holds three assertions more than the plan's three: a KEV feed that is not `https://`, an aperture entry that is no severity, and a misspelled key under `support` | FR-4 names the address pattern and FR-2 any depth; an untested key would stay open | Kept. The maps of `triage` stay with slice 1.6 |
| 2026-12-07 | 1.5 | Two rules of `triage` are the schema's own, where the spec says each pattern mirrors a refusal of its reader: `kev_feed` must start with `https://`, and an aperture word must be one of the five Trivy takes | Measured on 172 edited copies: `triage-policy.sh` prints any non-empty feed address and takes any aperture word that has a ceiling keyed alike. FR-4 names the address pattern; Trivy 0.72.0 refuses every other severity word at the scan | Kept, each said in a comment at its key; listed for the owner in the pull request |
| 2026-12-07 | 1.6 | `triage.resolved_labels` is five named grades of one shape, not a map whose keys are data as FR-5's note lists it; and case 7 holds more assertions than the plan's three (a ceiling's value, a label's colour, a drill's address under a new name, a misspelled grade) | `triage-policy.sh` asks for the five grades by name and the lifecycle tool looks labels up by them, so `fixd` for `fixed` would pass a key pattern on the pull request and fail the first rescan after the merge | Kept: a misspelled or missing grade fails on the pull request by name. The cost is one schema line for a sixth label, which no code reads today; FR-5's note corrected in the spec with this slice |
| 2026-12-08 | 1.6 | Four more rules are the schema's own: a label's `name` and `description` are text, an all-digit colour needs its quotes, a colour with a leading `#` is refused, a drill's name is text. Parts of the typed maps are held by measurement and by no assertion (the three severity words outside today's aperture as ceiling keys, whitespace before a drill's address, the shape of the four grades other than `fixed`) | Measured on 197 edited copies against `triage-policy.sh` and on 20 one-part-changed variants of the schema: `name: 007` reaches GitHub as 7, `000000` as 0, a bare `on` as a drill's name finds no drill. The spec's criteria ask for one fault per kind of pattern, not one per schema line | Kept, each named in a comment at its key; listed for the owner in the pull request |
| 2026-12-08 | 1.7 | Case 8 holds nine assertions where the plan names four: an issuer that is not `https://`, a required attestation that holds no list, a required attestation keyed by a word that is no attestation type, and two guards that a new required attestation and a new role pass | Measured: `render-verification.sh` walks four attestation types and drops any other key without a word, so `spdxjsn` for `spdxjson` takes the SBOM requirement out of the rendered admission policy and no script names the key. The policy file says a fork extends the roles, so a role's name is data although `check-provenance.sh` asks for `releaser` by name | Kept: the attestation types are held to the four words (the schema's own rule, as the five severities); `roles` stays a map keyed by data |

---
