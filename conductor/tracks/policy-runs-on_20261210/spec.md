# Track specification: Each job's runner declared in the policy file and held to it

## Overview

**Track ID:** policy-runs-on_20261210
**Type:** feature
**Priority:** medium (the fourth of the small steps of RFC 0003; nothing waits on a clock)
**Created:** 2026-12-10
**Author:** the owner, drafted by the agent
**Spec source:** `.specs/dhc-catalogue-mvp/tasks.md` task 21.5 (task group 21, the declared home finished); Req 7.7 and 7.10, both amended by this track's pull request, 7.11 (the ledger) and 7.12 (the schema); design.md's policy-file paragraph as amended here; [RFC 0003](../../../docs/decisions/rfc-0003-configuration.md), "What should be settable and is not", item 7, and its proposal's step 4

### Description

Every job of a workflow names the machine it runs on in one line, `runs-on:`. Example: chart.yml's job `gate` says `runs-on: ubuntu-latest`, a fresh Ubuntu machine that GitHub hosts. GitHub reads that line as written, so it cannot come from another file at run time, the way a schedule or a permission cannot.

Fourteen jobs in seven workflow files carry such a line. Thirteen say `ubuntu-latest`. One says `ubuntu-24.04`: e2e.yml's job `e2e`, pinned on 2026-11-02 while `ubuntu-latest` moves to Ubuntu 26.04, because kind 0.33.0 cannot load what that Docker saves (kind issue 3795). The reason stands in a comment of e2e.yml, and its lift condition is a todo item.

What goes wrong. Acme runs the catalogue on machines of its own, larger ones or ones inside its network, labelled `[self-hosted, linux]`. It edits thirteen of the fourteen lines and forgets chart.yml's `gate`. Nothing fails: that job keeps running on GitHub's machines, and no review of the policy file shows where any job runs.

This track declares the runner in `catalogue-policy.yaml` and holds every job to it with the check that already holds the schedules, the permissions, the dispatch inputs and the top-level `env:` lines: `scripts/lint-workflow-policy.sh`, validate's step "workflow schedule + permissions vs policy file (Req 7.10)". No workflow file changes: every job keeps the runner it has.

Who gains on the day it merges: nobody yet, the catalogue runs where it runs today. It is groundwork for a fork on other machines, and it puts the e2e pin and its reason where a review of the policy file sees them.

### How the runner is written down (open question 1; the owner chose B on 2026-12-10)

Three ways, each told through the same two events: Acme moves to `[self-hosted, linux]` and forgets chart.yml's `gate`; later a new workflow arrives with one job on `ubuntu-latest`.

- **A, one line per job.** Fourteen entries under `workflows.<file>.jobs.<job>.runs-on`, e2e's with its reason. Acme edits fourteen lines in the policy file and fourteen in the workflows. Forgotten in the workflow alone, `gate` fails validation by name. Forgotten in both places, both still say `ubuntu-latest`, they agree, and validation is green: `gate` runs on GitHub's machines. The new workflow fails until its job has a line.
- **B, one default and its exceptions (the owner's choice).** One key, `runner: ubuntu-latest`, for every job, and one exception, `workflows.e2e.yml.jobs.e2e.runs-on: ubuntu-24.04`, with its reason. Acme edits the one line; validation names every job still on `ubuntu-latest`, and stays red until the fourteen workflow lines follow. Forgetting `gate` needs a red run first. The exception for e2e stays where Acme reads it, below the default. The new workflow's job runs on the default and needs no line; on another runner it fails until it has its exception.
- **C, today's state.** No declaration. Acme edits fourteen workflow lines, forgets one, and nothing says so.

The owner chose B on 2026-12-10, as drafted and recommended: one line says where the catalogue runs, the one job that runs elsewhere says so with its reason, and the lint does the counting. The RFC's wording, "declared per job", is kept in effect: every job is held, and the declaration is written once.

### Background

The owner asked on 2026-12-06 for every value that can be set in this repository and for what is missing. RFC 0003 answered with eight items; the seventh is the runner, and its proposal orders it fourth. On 2026-12-07 the owner decided that the small steps land in this repository. The first three merged: the schema of the policy file (#494, task 21.2), the log's and the feeds' addresses (#500, task 21.3) and every definition held to the registry namespace (#507, task 21.4).

The runner joins criterion 7.10 rather than a criterion of its own, as a workflow's environment values did with task 21.3: the same check, the same refusal, one more kind of value. Task group 21's note said each later step would bring its own criterion; this pull request corrects it for 21.5.

### The state on 2026-12-10

Measured at main c8c1290.

- Seven workflow files, fourteen jobs, each with one `runs-on:` line holding one label: `ubuntu-latest` thirteen times, `ubuntu-24.04` once (e2e.yml, job `e2e`). RFC 0003 counted the same at b04ef80.
- No job calls a reusable workflow (a job-level `uses:`), and no `runs-on:` holds a list, a group or an expression.
- `catalogue-policy.yaml`, section `workflows`: per file its `schedule`, `inputs`, `env` and `permissions`, and under `jobs` the permissions of the two jobs that carry a block of their own (build.yml's `release`, rescan.yml's `page`). Nothing about runners.
- `scripts/lint-workflow-policy.sh` (207 lines; its suite, 32 assertions) reads a job's entry under `jobs` for its permissions only. A declared job whose workflow job has no permissions block fails ("declared job '<job>' permissions are not present in the workflow"), so an entry that held a runner alone would be refused today.
- The schema, `catalogue-policy.schema.yaml`: a job's entry is `permissions`, required. The policy file has no key for a runner.

## Functional requirements (EARS)

Each requirement is one EARS statement that passes the repository's validator (`node .claude/skills/ears-notation/scripts/ears-validator.js`, run over the statements in its acceptance-criteria shape); the notes beneath it carry the detail the statement binds. FR-1 to FR-4 follow option B of open question 1, the owner's choice of 2026-12-10; the notes say what A would have changed.

### FR-1: The runner declared (Req 7.7 as amended, 7.12)

THE Repository SHALL declare in `catalogue-policy.yaml` one runner for every job and, under a workflow's declaration, its own runner for each job that runs elsewhere.

Notes: `runner: ubuntu-latest` at the top level, and `workflows.e2e.yml.jobs.e2e.runs-on: ubuntu-24.04` with the pin's reason in a comment. A runner is written as GitHub takes it: one label, a list of labels, or a group with its labels. The schema requires `runner`, admits those three forms there and at a job's `runs-on`, and lets a job's entry carry a runner, permissions or both. Under A there is no `runner` key and every job has its entry.

### FR-2: Each job held to its runner (Req 7.10 as amended)

IF a job's `runs-on` differs from the runner that `catalogue-policy.yaml` declares for that job THEN THE CI Pipeline SHALL fail validation naming that workflow, that job and both runners.

Notes: the runner declared for a job is its own entry's `runs-on` where it has one, the top-level `runner` otherwise. Equal means equal as parsed YAML, the rule the lint applies to a permission: `ubuntu-latest` and `[ubuntu-latest]` differ there, though GitHub reads both the same, and the message shows both. A job that calls a reusable workflow has no runner of its own and is passed over; the called workflow's jobs are held in their own file. A job with neither `runs-on` nor `uses:` is one GitHub refuses to run, and the lint names it as a job without a runner.

### FR-3: A declared runner for a job that is not there (Req 7.10 as amended)

IF `catalogue-policy.yaml` declares a runner for a job that its workflow does not carry THEN THE CI Pipeline SHALL fail validation naming that workflow and that job.

Notes: the direction review D3 added for a schedule: an exception left behind when a job is renamed or removed fails, as a declared input the workflow lacks does. Without a top-level `runner` (a policy file the schema refuses first in validate, but the lint runs alone too), the lint fails once naming the key, not once per job.

### FR-4: A job's entry without permissions (Req 7.10)

IF a job carries a permissions block that its declaration does not name, or its declaration names permissions that the job does not carry, THEN THE CI Pipeline SHALL fail validation naming that job.

Notes: today an entry under `jobs` exists only for a job with permissions of its own, and the lint requires the block of every declared job. With a runner in an entry, e2e's job `e2e` has an entry and no block of its own: it inherits e2e.yml's `contents: read, packages: read`. So an entry that holds a runner alone asks for no block, and a job with such an entry that carries a block fails as before. Under A every job has an entry, so this requirement matters thirteen times.

### FR-5: The live exercise and its record (Req 7.11)

THE Repository SHALL record one live refusal on its task 21.5 pull request, restored by its next commit: the declared runner changed in `catalogue-policy.yaml` alone and refused by validation naming each job that differs.

Notes: the precedent is 7.10's environment half, drilled on #500 by changing the policy file alone. The workflows stay as they are, so no job runs anywhere else during the drill. Under B the drill changes `runner` and validation names thirteen jobs, the e2e job passing on its exception; under A it changes one job's line and names that job. Rehearsed locally first. Ledger row 7.10 gains its runner half; one LOG entry.

### FR-6: Named for a reader (Req 7.1, 7.4, 9.21)

THE Repository SHALL name the declared runner in `catalogue-policy.yaml`'s comment at its key, in `docs/user-manual.md` and in `docs/lanes.md`.

Notes: the manual: the lint's row in the script table, the passage on what a fork edits, one troubleshooting row for the refusal. `docs/lanes.md`: the row "Workflow values". validate's step keeps its name, "workflow schedule + permissions vs policy file (Req 7.10)", as it did when inputs and environment values joined it: other documents and the ledger cite it by that name. No register row: the workflow lines are edited by hand as a schedule's are, and the lint names each one that is left.

### FR-7: What stays as it is (Req 7.10)

THE Repository SHALL keep every workflow file as it is on main.

Notes: every job keeps its runner, e2e's pin included; validate already runs the lint and its suite. The pin's lift stays a todo item of its own.

## Scope

### In scope

- The runner's key and a job's `runs-on` in the policy file and the schema (FR-1)
- The workflow policy lint: each job held to its runner, both directions, a job's entry without permissions (FR-2 to FR-4)
- The live exercise, ledger row 7.10 and the LOG entry (FR-5); the documents (FR-6)

### Out of scope

- Moving any job to another runner, the e2e pin's lift among them
- Reading the runner at run time (a first job that reads the policy file and hands its value to the others): that job needs a runner of its own, and every workflow gains a job and a wait
- The other small steps: a record per product, the `smoke` kind, the adopter's name in one pass (tasks 21.6 and 17.5, RFC 0003's fifth step)

## Dependencies

| Dependency | Type | Status | Notes |
| --- | --- | --- | --- |
| The spec amendment: 7.7 and 7.10 amended | spec | in this pull request | The criteria, ledger row 7.10's runner half, the task entry |
| The schema of task 21.2 | code | merged (#494) | The runner's key and its forms are lines of it |
| `scripts/lint-workflow-policy.sh` | code | on main | Gains the runner; its other rules unchanged |

## Risks

| Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- |
| A pull request open at the merge adds a job or changes a runner | low | validation fails on it by name until the policy file says the same | That is the check working; under B a new job on `ubuntu-latest` passes as it is. Open pull requests that touch a workflow's `runs-on` are listed in the second pull request's body |
| Renovate proposes a newer versioned runner for e2e's job, `ubuntu-24.04` to the next one | medium, once GitHub publishes it | Renovate's pull request changes e2e.yml alone and fails validation naming the job, until a person moves the exception in the policy file too | Measured: `renovate.json5` enables the `github-actions` manager, which follows versioned runners through the `github-runners` datasource, "pinned by version, reviewed at merge". The pin is held on purpose (kind issue 3795), so a bump is a reviewed two-line change either way; `ubuntu-latest` carries no version and gets no bump |
| The new entry of e2e's job is read as a permissions declaration | medium without FR-4 | validation fails on main's own e2e.yml | FR-4 is its own slice, before the policy file gains the entry |

## Open questions (the owner's calls)

Each is put in the pull request that carries this spec, with its options and costs.

- [x] 1. How the runner is written down: one line per job (A), one default and its exceptions (B, drafted), or no declaration (C)? The owner chose B on #510 on 2026-12-10.

## References

- `.specs/dhc-catalogue-mvp/requirements.md` Req 7.7, 7.10, 7.11, 7.12; `.specs/dhc-catalogue-mvp/tasks.md` task group 21; `.specs/dhc-catalogue-mvp/design.md`, "Declared values live in one file"
- `scripts/lint-workflow-policy.sh` with its suite; `catalogue-policy.schema.yaml`, the shapes `workflow` and `job`
- `catalogue-policy.yaml`, section `workflows`
- `.github/workflows/e2e.yml`, the comment above the job `e2e`'s `runs-on`; `.github/workflows/validate.yml`, the step "workflow schedule + permissions vs policy file (Req 7.10)"
- `conductor/workflow.md`, principle 5: every check fails by name citing its criterion
- `docs/live-evidence.md` row 7.10, whose environment half is this drill's precedent
- [RFC 0003](../../../docs/decisions/rfc-0003-configuration.md): "What should be settable and is not", item 7; option B
