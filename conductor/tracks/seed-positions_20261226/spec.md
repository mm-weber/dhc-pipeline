# Track specification: The positions a new catalogue starts with

## Overview

**Track ID:** seed-positions_20261226
**Type:** chore
**Priority:** medium (no clock; task 12.1, the successor's cut, reads its policy file's positions)
**Created:** 2026-12-26
**Author:** the owner, drafted by the agent
**Spec source:** the owner's go of 2026-12-25 for steps 5 to 7 of RFC 0003's proposal (asked "Shall I start the track for the name `mm-weber` (steps 5 to 7 of RFC 0003), with the requirement as its first pull request?", the owner answered "Yes") and "610 merged, continue" of 2026-12-26; `docs/decisions/rfc-0003-configuration.md`, step 6 of its proposal ("A seed file with the product's defaults") and its open question 2; `.specs/dhc-catalogue-mvp/tasks.md` task 12.1 and task group 31

### Description

**The question.** RFC 0003 names three positions that a copy of `catalogue-policy.yaml` inherits "without their reasons". Which value does a new catalogue start with at each, and where does it learn that?

**The three switches today.**

| Switch | Here | What the value does | Decided where |
| --- | --- | --- | --- |
| `release.provenance` | `report` | provenance is attested and reported; the admission policy admits an image without it | design Decision 15; `required` for the successor by the owner's call of 2026-10-28 (task 12.1) |
| `release.fail_closed` | `false` | a finding nobody has decided yet is released as `under_investigation` | design Decision 6, option A; option B, fail closed, was rejected there |
| `consumers.gating` | `false` | a statement that does not land in the second scanner is named and stops nothing | design Decision 10 |

So the RFC's question is answered by decisions that exist. One value differs from this repository's: `release.provenance`.

**Measured on 2026-12-26.**

- **The state here:** status issue #479, rescan run 51953877636: "provenance: 21 of 21 supported digests and platform manifests carry an admissible SLSA provenance attestation (mode report, Req 2.29)", and 6 findings undecided, all on grafana (issues #546, #548, #549, #550 and #554).
- **The file:** 557 lines, 337 of them comments. 44 commits have changed it, 20 of them since 2026-12-01. Five comments record a drill of a switch with its run. Example, at `fail_closed`: "Drill 16.9 (track fail-closed-release_20261027) turned it on for one dispatched build of drill-app, whose HIGH was uncovered (run 40691384018, 2026-10-28) ... off again here the same day (LOG 2026-10-27)."
- **A copy with the mode `required`:** `scripts/render-verification.sh --check` names three files that differ; the rendering writes them (17 lines added, 4 removed). `policies/verify-catalogue-images.yaml` gains the rule whose message is "no SLSA provenance attestation from the releaser with the five declared values (Req 2.28)".
- **Three copies of main 57512cf8, every step of validate run on each** (145 steps; "renovate validator signatures" left out, its host cannot be reached from the devcontainer):

| Copy | exit 0 | not run | exit 1 |
| --- | --- | --- | --- |
| unchanged | 143 | 2 (they need a pull request's base) | 0 |
| `release.provenance: required`, rendered | 143 | 2 | 0 |
| `required`, `release.fail_closed: true`, `consumers.gating: true`, rendered | 141 | 2 | 2 |

- **The two red steps of the third copy** are this repository's own suites, not the scripts they test: "vex-portability block unit tests (Req 9.12)" (1 case) and "consumer-smoke unit tests (Req 9.13)" (8 cases). Each copies the live policy file into its sandbox and assumes the switch is off. Example: `FAIL good day`, with `::error::vex-portability: smoke ghcr.io/acme/dhc/grafana@sha256:aaaa: CVE-2026-2002 (pkg:apk/alpine/libssl3@3.5.7-r1) suppressed by trivy is reported by grype (consumers.gating is true)`. A catalogue that turns `consumers.gating` on would find validate red at both steps.

### What changes for whom

- **Whoever starts a new catalogue:** each of the three switches says in its own comment which value a new catalogue starts with and why. One edit follows, `release.provenance: required`, and one run of the rendering. The manual's section for a copy names it.
- **A catalogue that turns the gating switch on:** validate stays green.
- **A reader of this repository's policy file:** the record of a drill is read in the ledger row the comment names, no longer in the comment.
- **This repository:** no value changes. No script, no workflow and no rendered file behaves differently.

### The design, as drafted

1. **No second file.** RFC 0003 proposed "a seed file". With one value differing, the policy file itself says what a new catalogue starts with (open question 4).
2. **Each of the three switches states the position and its reason** in its comment, taken from the design's decisions.
3. **The five drill records leave the comments.** Each comment names the ledger rows that hold the runs (open question 5).
4. **The manual's section for a copy gains a fifth item,** the provenance mode.
5. **Two suites set the switch they test** in their own sandbox, so a catalogue's position cannot turn them red.
6. **No criterion is added.** The work rests on Req 7.7 (every declared value in the policy file), Req 2.28 and Req 9.19 (what `required` demands and what may be claimed under it), Req 9.12 and Req 9.13 (the two suites).

## Functional requirements (EARS)

### FR-1: The position stated at the switch (Req 7.7)

THE Repository SHALL state in that catalogue policy file, beside its provenance mode, its fail-closed switch and its consumer gating switch, the position a new catalogue starts with and that position's reason.

**Acceptance criteria:**

- [ ] `release.provenance`: `required` for a new catalogue, with the reason this repository stands at `report` and the rendering that follows an edit
- [ ] `release.fail_closed`: off, with design Decision 6's reason and whom the other position serves
- [ ] `consumers.gating`: off, with design Decision 10's reason and whom the other position serves
- [ ] No value of the file changes: its parsed content equals main's

### FR-2: A drill's record in the ledger, not in the file (Req 7.7, 7.11)

WHERE a comment of that catalogue policy file records a drill of a switch THE Repository SHALL name in that comment the ledger rows that hold that drill, and SHALL cite no run and no log date of that drill there.

**Acceptance criteria:**

- [ ] The five comments: `fail_closed` (rows 2.12, 2.13), `publish_policy` (2.15, 2.17), `page` (6.61, 6.62), `provenance` (2.28 to 2.30), `kev_ceiling` (6.46, 6.47)
- [ ] Each run the comments cited stands in a ledger row and in `triage/LOG.md` (six runs, checked before the edit)

### FR-3: What a new catalogue sets, in the manual (Req 2.28, 9.19)

THE Repository SHALL name in its user manual's section for a copy the provenance mode a new catalogue sets, the rendering that follows and the Build level its security policy may then claim.

**Acceptance criteria:**

- [ ] Part V, "Forking": a fifth item beside the four of track `catalogue-name_20261225`
- [ ] It says which catalogue stays at `report` or `off`

### FR-4: A suite holds under either position (Req 9.12, 9.13)

WHILE that catalogue policy file's consumer gating switch is on THE Repository's suites for its portability block and its consumer smoke test SHALL pass as they pass while that switch is off.

**Acceptance criteria:**

- [ ] Seen failing first: on a copy with the switch on, `scripts/vex-portability_test.sh` fails 1 case and `scripts/consumer-smoke_test.sh` 8
- [ ] Both pass on this tree and on a copy with the switch on; no case removed or weakened
- [ ] `scripts/portability-step_test.sh` and `scripts/vex-consumer_test.sh`, which copy the policy file too, pass in both places unchanged

### FR-5: The positions, rehearsed (Req 2.28)

THE Repository SHALL record one rehearsal of a new catalogue's positions over a copy of its own tree, with every check that passed and every check that failed with its reason.

**Acceptance criteria:**

- [ ] The three copies of the table above, each step named with its result, in `triage/LOG.md`
- [ ] After FR-4, the two suites run again on the copy with the gating switch on

## Scope

### In scope

- Comments of `catalogue-policy.yaml` at five switches
- One item in the manual's section for a copy; RFC 0003's question 2 drafted to its answer
- Two test suites, a few lines each
- One LOG entry

### Out of scope

- **This repository's own positions:** it stays at `report`, off and off
- **A check that a copy set `required`:** none is built. `scripts/release-policy.sh . check` prints the positions in one line (on the second copy: `release-policy: public=true fail_closed=false publish_policy=on-change page=true provenance=required schedule="47 4 * * *" 2 platform(s): linux/amd64, linux/arm64`), and the preflight of step 7 can show that line
- **What else a new catalogue's tree carries** (task 12.1's "cleaned tree"): its `SECURITY.md` with its own epoch and Build level, its own must-reject control, its removed list, its ledger
- **The preflight** (RFC 0003, step 7): a track of its own

## Dependencies

- None open. Track `catalogue-name_20261225` is merged (#603, #605, #610)

## Risks

| Risk | What holds it |
| --- | --- |
| A comment edit changes a value | The parsed file is compared with main's; `scripts/release-policy.sh . check`, the schema check and the rendering's drift check run on it |
| A copy forgets `required` and claims Build L2 | Req 9.19 ties the claim to the mode; the manual's item names both together. Nothing checks it mechanically (out of scope above) |
| The suite fix weakens a case | No case is removed; both suites run on this tree and on a copy with the switch on |

## Open questions (the owner's calls)

Questions 1 to 3 are decisions already taken, shown so that each can be overruled. Each choice is given on one example: today, what you get, what you give up, the other choice.

1. **`release.provenance` for a new catalogue: `required` (drafted, the owner's call of 2026-10-28) or `report`?**
   - **Today:** here the mode is `report`. Status issue #479: 21 of 21 supported digests carry provenance; the admission policy admits an image without it.
   - **What you get with `required`:** the rendered policy refuses an image without the statement ("no SLSA provenance attestation from the releaser with the five declared values (Req 2.28)"), and the catalogue's `SECURITY.md` may claim Build L2 (Req 9.19).
   - **What you give up:** a later step back to `report` lowers the claim to Build L1. At a release nothing: a digest whose provenance cannot be attested gets no tag under `report` either (Req 2.9).
   - **The other choice, `report`:** the same new catalogue attests the same statements, its policy admits an image without one, and its claim stays at Build L1. Not recommended: a new catalogue has no digest from before provenance, which is this repository's one reason for `report`.
2. **`release.fail_closed` for a new catalogue: off (drafted, design Decision 6) or on?**
   - **Today:** grafana has 6 undecided HIGH findings, the first from 2026-12-16 (CVE-2026-97044, issue #546, is one). With off, the next rebuild of grafana that publishes is released, and its attested statement says `under_investigation` for each.
   - **What you get with off:** that rebuild reaches consumers with whatever fixes its packages carry.
   - **What you give up:** a consumer who follows the tag alone receives a digest with open HIGH findings; the statement, the status and the issue say so, the tag does not.
   - **The other choice, on:** that rebuild is refused, nothing is signed or tagged and the run is red, as on the drill of 2026-10-28 (run 40691384018: `drill-app: 2 uncovered finding(s) in the release-time scan of sha256:925dd22c2ead...: CVE-2025-30204 (HIGH github.com/golang-jwt/jwt/v5@v5.2.1, fixed: 5.2.2)`). Consumers keep the previous digest, which has the same 6 findings and none of the rebuild's fixes. Not recommended as the start: one maintainer's undecided finding would hold back every later fix of that image.
3. **`consumers.gating` for a new catalogue: off (drafted, design Decision 10) or on?**
   - **Today:** no divergence between the two scanners stands in `triage/LOG.md` or the ledger, so the example is the suite's, made up: CVE-2026-2002 in `libssl3`, silenced for Trivy by a statement and still reported by Grype. With off, the day's block names it and every check stays green.
   - **What you get with off:** a difference in the second scanner's matching never stops a pull request, a rescan or the smoke test.
   - **What you give up:** a consumer who scans with Grype sees a finding the statement was meant to answer, and nothing here turns red for it.
   - **The other choice, on:** the pull request's gate, the rescan and the smoke test fail on that line (`... suppressed by trivy is reported by grype (consumers.gating is true)`). Not recommended as the start: statements are written for Trivy's matcher, and a change in Grype's database would turn the daily rescan red with no fault in the catalogue.
4. **Where a new catalogue learns its positions: in the policy file's own comments (drafted), or in a second file, the RFC's "seed file"?**
   - **Today:** a copy inherits `provenance: report` with a comment about a release of this repository on 2026-11-20.
   - **What you get with the comments:** the copy's one file says "A new catalogue starts with required" at the line itself. The copy edits that line and runs the rendering: measured on a copy, three files change and all 143 steps pass.
   - **What you give up:** nothing checks that a copy made the edit.
   - **The other choice, a second file:** a `catalogue-policy.seed.yaml` of the same 557 lines with `required` in it, and a new lint that holds the two files equal elsewhere. The copy replaces one file with the other. The price: each of the 20 commits that changed the policy file since 2026-12-01 would have edited both files. Not recommended for one differing value.
5. **The five drill records: out of the comments, the ledger rows named (drafted), or left where they stand?**
   - **Today:** the comment at `fail_closed` cites run 40691384018 and "off again here the same day (LOG 2026-10-27)". In a copy, "here" is another repository.
   - **What you get:** the comment says "Shown live in both positions (ledger rows 2.12 and 2.13)"; row 2.13 holds the same run.
   - **What you give up:** a reader of the file needs one more step, to the ledger, to see the run.
   - **The other choice, left as they stand:** nothing to review here, and every copy carries five records of this repository's drills in the file it edits first.

## References

- `docs/decisions/rfc-0003-configuration.md`: "What should be settable and is not", item 5; step 6 of the proposal; open question 2
- `.specs/dhc-catalogue-mvp/design.md`: Decisions 6, 10 and 15
- `.specs/dhc-catalogue-mvp/requirements.md`: Req 2.9, 2.12, 2.13, 2.28 to 2.30, 7.7, 9.12, 9.13, 9.19
- `SECURITY.md`, "SLSA Build level"; `docs/user-manual.md`, Part V, "Forking"
- `.specs/dhc-catalogue-mvp/tasks.md`: task 12.1 and task group 31
- Status issue #479 and rescan run 51953877636; ledger rows 2.12, 2.13, 2.15, 2.17, 2.28 to 2.30, 6.46, 6.47, 6.61, 6.62
