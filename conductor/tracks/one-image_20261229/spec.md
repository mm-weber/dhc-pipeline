# Track specification: A catalogue of one image passes every check and suite

## Overview

**Track ID:** one-image_20261229
**Type:** feature
**Priority:** medium (no clock; task 12.1, the successor's cut, starts from such a tree)
**Created:** 2026-12-29
**Author:** the owner, drafted by the agent
**Spec source:** the owner's "Yes please setup a track and start building" of 2026-12-29, asked "Shall I open the spec pull request for a track that makes a one-image catalogue pass every check and suite before the cut?"; the owner's decision of 2026-12-28 that a new catalogue starts with the small Go service switched on and the other images as templates, switched off; `.specs/dhc-catalogue-mvp/tasks.md` task 12.1 and task group 33

### Description

**The question.** Does this repository still pass its own validation when it holds one image instead of seven?

**Two trees, both real for an adopter.**

- **Switched off:** `active_set` names `hardened-app` alone. The other six definitions and their charts stay as templates. Their product and smoke records leave the policy file, as the manual's "Deactivate a definition" asks. This is how the successor starts.
- **Removed:** the other six definitions, their three charts, the statements under `triage/vex/` and grafana's exceptions are deleted too. This is what an adopter does who keeps no example.

**Today, measured on 2026-12-29 on copies of main 0eaa8993.** `provenance-real_test.sh` was not run: it needs a cosign this devcontainer does not have.

| Place | Switched off | Removed | Why |
| --- | --- | --- | --- |
| the 27 repository checks (`lint-*.sh`, the rendering and policy checks) | pass | pass | |
| 94 shell suites, the three below among them | 2 fail | 3 fail | |
| `scripts/lint-policy-schema_test.sh` | 5 failures | 5 failures | its faults go into the line `  grafana:` of the policy file |
| `scripts/lint-probes_test.sh` | 1 failure | 1 failure | case 13 asks for "7 active definition(s)" |
| `scripts/lint-pins_test.sh` | pass | 22 failures | its cases copy grafana's definition and the charts of grafana, valkey and cert-manager |
| `test/renovate/managers.test.mjs` | 4 failures | ends on a missing file | it reads the seven definitions by name and expects none switched off |
| `test/e2e`, `TestProbeDeclarations` | pass | 3 probes named | a registered probe no chart declares is an error |
| `validate.yml`, step "chart pins and compat decisions" | pass | fails | it lists the four charts by name (line 40) |

**A correction.** The four-role review of 2026-12-28 named three suites and the chart list. The Renovate test and the Go test were not run then.

### What changes for whom

- **The successor's first pull request** is not a repair of its own tests.
- **An adopter** removes the examples and edits no test.
- **This repository:** each pull request also runs its checks and suites on the two copies. Nothing published changes.

### The design, as drafted

1. **A case about a rule brings its own example.** The fault cases of `lint-policy-schema` edit the first product record of the file, whatever its name.
2. **A case about a shipped file runs where that file is.** Example: "the shipped grafana definition passes" runs here and prints one line saying it was left out in a tree without grafana. The full tree of this repository runs all of them.
3. **`validate.yml` checks every chart directory it finds,** as `chart.yml` does.
4. **One command writes the two copies:** `scripts/one-image-copy.sh off|removed <new directory>`. It writes to a new directory and never to the tree it reads.
5. **One job in `validate.yml`, once per copy,** runs the commands validation's own steps name, read from `validate.yml`, so a new suite is included without a second list.

## Functional requirements (EARS)

### FR-1: Validation passes on one image (Req 7.24, new)

WHILE a tree of this repository has one active definition, every other definition switched off or removed with its chart, its records and its triage decisions, THE CI Pipeline SHALL pass every check and every test suite of validation that needs no base to compare with.

**Acceptance criteria:**

- [ ] The six places of the table pass on both copies
- [ ] On the full tree each suite runs at least the cases it runs today; a case left out for a missing example prints a line that names the example
- [ ] A fault planted in a shipped example (grafana without its checksum step) is still refused on the full tree

### FR-2: Both copies on every pull request (Req 7.25, new)

WHEN a pull request opens or gains commits THE CI Pipeline SHALL write two copies of its tree reduced to one active definition, one with every other definition switched off and one with every other definition removed, and SHALL run on each copy every check and every test suite of validation that needs no base to compare with.

**Acceptance criteria:**

- [ ] The commands come from `validate.yml`; a command left out is named with its reason
- [ ] No command found is a failure, never a pass
- [ ] The kept definition is the first entry of `active_set`, so an adopter's own image serves as well

### FR-3: A failure names the copy (Req 7.26, new)

IF a check or a test suite fails on one of those copies THEN THE CI Pipeline SHALL fail validation naming that copy and that check or suite.

**Acceptance criteria:**

- [ ] Every failing command of one run is named, not only the first

### FR-4: Shown live (Req 7.11)

THE Repository SHALL record one pull request whose copies pass and one that validation refused because a suite names an example image.

**Acceptance criteria:**

- [ ] A drill pull request, never merged, adds a case that needs grafana: the job red on the copy without it, naming the suite
- [ ] Ledger rows 7.24 to 7.26 and one LOG entry

## Scope

### In scope

- The six places of the table; `scripts/one-image-copy.sh` with its suite; the job in `validate.yml`; the manual, the ledger, the LOG

### Out of scope

- **Tooling and catalogue in separate repositories,** and any split of `lint-pins.sh` or of the workflow shell (RFC 0001): after the cut
- **The switch itself:** this repository keeps its seven images active
- **A release or an e2e install from a copy:** nothing is published from one
- **`provenance-real_test.sh` on the copies:** it reads no catalogue file and needs two tools installed

## Dependencies

- None open. Track `preflight_20261226` adds a suite and a validate step; the job picks both up

## Risks

| Risk | What holds it |
| --- | --- |
| A case left out on a copy is left out here too, unseen | The case prints its line; FR-1 counts the cases on the full tree before and after |
| The job finds no commands and passes | FR-2: none found is a failure |
| The copies' job is slow | 2,807 and 2,382 seconds summed over 94 suites, nine at a time on the devcontainer; about 10 to 12 minutes per copy with four at a time (inferred). It runs beside the other jobs. Measured on GitHub in phase 2 |

## Open questions (the owner's calls)

Each choice is given on one example: today, what you get, what you give up, the other choice.

1. **After the repair: a check on every pull request (drafted), or the repair alone?**
   - **Today:** `lint-probes_test.sh` asks for "7 active definition(s)". Nobody noticed that a one-image tree fails on it until it was tried.
   - **What you get:** a pull request that adds such a line is red the same day and names the suite.
   - **What you give up:** one more job, twice, about 10 to 12 minutes each beside the others (inferred), one script with its suite to keep. As a required check it also needs one click of yours in GitHub's ruleset `main_sec`, after the merge of phase 2.
   - **The other choice, the repair alone:** cheaper by one pull request. The next such line comes back unseen and an adopter finds it. Not recommended.
2. **Which copies: both (drafted), or the switched-off one alone?**
   - **Today:** switched off, three places fail; removed, six.
   - **What you get with both:** an adopter can delete `image/grafana` and `lint-pins_test.sh` still passes, where 22 of its assertions fail now.
   - **What you give up:** phase 1 repairs three places more, and the job runs twice.
   - **The other choice, switched off alone:** enough for the successor's first day. The first adopter who deletes grafana repairs our tests. Not recommended.
3. **A probe no chart uses any more: allowed (drafted), or still an error?**
   - **Today:** without grafana's chart, `TestProbeDeclarations` fails: `probe "http-health" is registered in test/e2e but no chart/*/chart.yaml declares it`.
   - **What you get:** the test logs that line and passes. The direction that protects an image stays an error: a chart that names a probe the code does not have.
   - **What you give up:** a probe left behind here is no longer refused, only logged. It is unused test code and touches no image.
   - **The other choice, still an error:** an adopter who removes grafana's chart also edits `test/e2e/probes_test.go`. Not recommended.
4. **Cases about a shipped example: left out where the example is missing (drafted), or moved to frozen copies of the examples?**
   - **Today:** `lint-pins_test.sh` case 95 checks the real `image/grafana/image.yaml`.
   - **What you get:** here it still checks the real file, so a grafana bump that breaks the rule is caught. In a tree without grafana it prints that it was left out.
   - **What you give up:** a tree without the examples runs fewer cases than this one.
   - **The other choice, frozen copies:** every tree runs every case, but on a copy that no longer follows the real file, plus about 1,200 lines of copied definitions. Not recommended.

## References

- `.specs/dhc-catalogue-mvp/requirements.md`: Req 1.13 to 1.19, 5.8, 7.4, 7.11, 7.16, 7.17
- `docs/user-manual.md`: "Deactivate a definition", "Add an image definition"
- `docs/decisions/rfc-0001-modularity.md`
