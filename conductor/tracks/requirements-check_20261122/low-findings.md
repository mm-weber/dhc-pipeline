# The low findings, F39 to F94: decision sheet

**What this is.** The 56 low findings of [review.md](./review.md) (F39 to F94), each put as a decision: what it is, what the code does today, who is affected, and two to four options with cost and risk. F1 to F38 are decided in review.md; where one of those decisions (or a phase 3 cluster in [plan.md](./plan.md)) already covers or changes a low finding, the entry says so, and "covered by F<n>'s fix" is an option where that is true.

**How it was checked.** Every `file:line` below was opened in this worktree on 2026-11-29 (branch at b233a53). Since the review's commit (b8f1844) only a few files outside this track changed, all in place or by appending (chart/valkey/chart.yaml and README.md, docs/CONVENTIONS.md, docs/live-evidence.md, tasks/todo.md, triage/LOG.md), so the review's line numbers still hold elsewhere. Where the code no longer says what the finding says, the entry has a line "Changed since the review". The review's probes on scratch copies were not repeated; where an entry rests on one, it says so.

**How to decide.** Tick one box per finding (`[x] 2`) and add a note if you like. The findings are in number order below; the table groups the ones that would naturally be decided together. A decision says what to do, not when: the cluster names are only where the work would fit.

**Where the suggestions are.** In [low-findings-suggestions.md](./low-findings-suggestions.md), one per finding, kept apart so you can decide first and compare after. Nothing in this file is a recommendation.

**Changed since the review:** F39 (the valkey date that made validate fail on every pull request was re-decided to 2026-12-24) and F56 (the valkey README's decision section is now longer). F55 has new live evidence from F12's debug run.

## The 56 findings, grouped

| Group | Finding | Title | Decided fix it touches |
|---|---|---|---|
| Validate runs and their reports | F39 | A failing validate step hides the lints after it | none |
| Validate runs and their reports | F61 | The none-proof report is not printed on every validation run | F39 (this sheet) |
| Validate runs and their reports | F58 | Two cases skip the daily compat-lapse report | none |
| Definition and tag lints | F40 | The lint does not check which build frontend a definition names | F5, cluster 3.12 (does not cover) |
| Definition and tag lints | F44 | Only the version part of a tag is checked | F28, cluster 3.15 (covers) |
| Definition and tag lints | F56 | The README half of the compat decision is unchecked | F28, cluster 3.15 (the marking) |
| Release path | F45 | Two publish reasons publish without showing what changed in the package set | none |
| Release path | F46 | The tag step moves every tag before it checks any | none |
| Release path | F47 | The rescan's switch step cannot fail on a malformed switch | none |
| Release path | F48 | The release-step lint does not see continue-on-error | none |
| Daily rescan: issues, status and page | F69 | "Attested" on the page means today's document was compiled, and a skipped digest shows "not attested" though it is | none |
| Daily rescan: issues, status and page | F70 | The "scanned without its VEX" safeguard can never trigger | F9, cluster 3.3 |
| Daily rescan: issues, status and page | F71 | One failed re-attestation withholds the whole day's status, issue and page | F3, cluster 3.3 |
| Daily rescan: issues, status and page | F72 | The status issue body grows without limit | none |
| Daily rescan: issues, status and page | F76 | "One issue per CVE" is one issue per scanner id, and a closed issue can be filed again | F24, cluster 3.3 |
| VEX evidence and LOG citations (next to F22) | F66 | The LOG citation is checked for existence, not for its evidence | F22, cluster 3.9 (covers part) |
| VEX evidence and LOG citations (next to F22) | F67 | "Never cite a module-level result" is not enforced | F22, cluster 3.9 (covers) |
| VEX evidence and LOG citations (next to F22) | F89 | A LOG citation can resolve to a heading inside a code block | F22 (3.9), F31 (3.16) |
| Exceptions and expiry | F65 | Only files named .trivyignore* count as Trivy ignore files, and temp/ and node_modules/ are skipped at any depth | none |
| Exceptions and expiry | F68 | A dead exception is not reported when a live sibling shares its id and statement | none |
| Exceptions and expiry | F77 | The documents say an expired exception reddens only the affected pull request; it reddens every one | none |
| Exceptions and expiry | F78 | "One implementation of expired" is at least four | open item in tasks/todo.md |
| Renovate | F54 | The documents say every built-in Renovate manager is off; two are on | cluster 3.13 |
| Renovate | F55 | lanes.md draws a refused refresh as a dead end; Renovate still opens the pull request | F12, cluster 3.13 (measured it) |
| Renovate | F85 | A newer major of a pinned tool waits for dashboard approval | F13, cluster 3.13 |
| Verification and provenance text (next to F11, F37) | F52 | The manual's artifact list calls BuildKit provenance the verifiable link and leaves out the SLSA statement | F37, cluster 3.2 |
| Verification and provenance text (next to F11, F37) | F53 | Decision 10 says the manual's recipe runs daily; the README's copy is what runs | F11, cluster 3.2 |
| Verification and provenance text (next to F11, F37) | F90 | The documents say the smoke test runs the recipe verbatim and reports every step's exit code | F11, cluster 3.2 (removes the pipefail half) |
| Verification and provenance text (next to F11, F37) | F91 | SECURITY.md says no digest has been revoked and no advisory published | F37, cluster 3.2 (same file) |
| Charts and e2e | F57 | cert-manager's CRD install flag is a deviation the README does not list | F28, cluster 3.15 (does not cover) |
| Charts and e2e | F62 | A pull request changing only test/go.mod runs no e2e test, though the documents say a harness change smoke-tests | F2, cluster 3.5 |
| Charts and e2e | F63 | design.md says e2e-framework creates the kind cluster; in CI the workflow does | none |
| Workflow-policy lint and dispatch inputs | F83 | A string permissions block crashes the workflow lint instead of naming the value | none |
| Workflow-policy lint and dispatch inputs | F86 | Two dispatch inputs have no allowed values, and drill substitutes are checked only at dispatch | none |
| Workflow-policy lint and dispatch inputs | F88 | The manual's line for the workflow-policy lint leaves out dispatch inputs | none |
| Pins and checksums | F84 | govulncheck's checksum is not recorded here | F30, F36 (3.14), F21 (3.9) |
| Owner action, time-bound | F92 | The terms memo's re-verification date has passed | F35, cluster 3.17 |
| Revocation schema | F94 | The revocation schema does not require the tombstone digest | none |
| Small document corrections | F41 | CONVENTIONS.md still says the drill definition declares a none proof | F28, cluster 3.15 (same file) |
| Small document corrections | F42 | The builder contract says nothing downstream reads a definition; several steps do | none |
| Small document corrections | F43 | The manual's list of validate checks is incomplete and out of order | none |
| Small document corrections | F49 | The manual's cron table names one publish reason of several | none |
| Small document corrections | F50 | Decision 6 says attestations use --recursive, and cites retired criteria | none |
| Small document corrections | F51 | Decision 6 still says workflows read the switches with yq | none |
| Small document corrections | F59 | CONVENTIONS.md says there is no kyverno binary in the devcontainer | none |
| Small document corrections | F60 | The hardened-app README says the image is private | none |
| Small document corrections | F64 | Nothing links a fix decision to a pull request | none |
| Small document corrections | F73 | The triage READMEs say the folders start empty | none |
| Small document corrections | F74 | triage/README.md says the Trivy gate consumes triage/vex/ | none |
| Small document corrections | F75 | triage/README.md says scan and feed failures soft-fail; a KEV failure fails the run | F9 (3.3), F18 (3.6) |
| Small document corrections | F79 | The manual's scan-gate steps leave out the KEV exception-tier step | F26, cluster 3.6 |
| Small document corrections | F80 | design.md says a drill run publishes attestations only | none |
| Small document corrections | F81 | The manual says a Pages dashboard does not exist yet | none |
| Small document corrections | F82 | yamllint skips three paths | none |
| Small document corrections | F87 | CONVENTIONS.md says the frontend compiles every definition on each PR build | F28, cluster 3.15 (same file) |
| Small document corrections | F93 | Decision 10 says the daily checks are all anonymous | F8 (3.8); kept-for-later I1 |

## F39: A failing validate step hides the lints after it

**In short:** The validate "conventions" job is one long list of steps, and GitHub stops a job at the first red step. So when an early step fails (yamllint, the chart pins, the revocation schema), the later lints never run, and their violations are not named in that run. The job is still red, so nothing bad merges; the cost is a second round trip to learn about the next problem.

**Today:**
- .github/workflows/validate.yml:12-15: one job, `conventions`; a grep finds no `if:` on any of its steps.
- validate.yml:22-25 yamllint, :29-33 chart pins and compat, :37-38 revocation schema, then :42-43 lint-pins.sh, :122-134 the active-set lint, :147-148 lint-probes.sh.
- .github/rulesets/main_sec.json:45: the job name is a required check, so a red job blocks the merge.
- triage/LOG.md:3843-3844 (PR #354): validate stopped at the accepted-risk lint, "one step short" of the active-set line that the build and e2e jobs printed.
- The rescan has the opposite rule, held by scripts/lint-rescan-steps.sh:11-14 (every step after the scan carries `always()`).
- **Changed since the review:** the trigger named in the review is gone. The valkey compat decision was re-decided on 2026-11-23: chart/valkey/chart.yaml:49-50 now reads `decided_at: 2026-11-23`, `review_by: 2026-12-24`, so step :29-33 no longer fails every PR from 2026-11-25. It will again from 2026-12-25 unless re-decided (scripts/lint-compat.sh:105-107).

**Who is affected:** The owner, reading a red run whose first named cause is not the only one. No release or consumer is affected. The review counts this as the reason Req 1.11, 1.16, 1.18 and 5.10 are only PARTIAL (see the Verdict section), and F61 depends on it.

**Options:**
1. **Leave it.** The job is red, the first failure is named, the next one shows after the fix. Docs only: none needed. Risk: the four criteria stay PARTIAL; on a compat lapse day every PR hides its own lint results until the date is renewed.
2. **Run every lint step regardless, with a lint that keeps it so.** Each lint step in `conventions` gets `if: ${{ !cancelled() }}` (the steps that install tools stay as they are, and a lint whose tool did not install refuses by name), and a small check, the twin of lint-rescan-steps.sh, fails validate when a lint step lacks it. Cost: two test-first slices (the check, then the conditions). Risk: a failed install step (yamllint's pip install also provides PyYAML for later lints, validate.yml:87-88) makes several later steps fail with noise instead of one clear line.
3. **Split the job into several jobs.** Independent jobs run in parallel and each reports alone. Cost: a restructure of validate.yml, new required checks in main_sec.json, and F32's `governance:` list (cluster 3.16) then names more jobs. More work than the finding is worth unless validate is restructured anyway.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F40: The lint does not check which build frontend a definition names

**In short:** Every definition starts with a `# syntax=` line naming the build frontend (the program that turns the definition into an image). The lint checks that this line exists and carries a digest, but not that it names the DHI frontend `dhi.io/build`. A definition could name another frontend, pinned by digest, and pass validate.

**Today:**
- scripts/lint-pins.sh:78-84: any `# syntax=` line must carry a 64-hex digest; :86-92: a definition must have such a line on line 1. Nothing compares the name.
- renovate.json5:85: Renovate tracks only `syntax=dhi.io/...`, so a foreign frontend would also never be updated.
- docs/user-manual.md:1623: the trust table names "Build frontend `dhi.io/build`".
- The review's probe (`docker/dockerfile:1@sha256:...` passes) was not repeated here: not verified by a run, but the code above has no name check.

**Who is affected:** Nobody today; held by review only. A frontend that cannot read the definition fails the build by accident; a re-hosted copy under another name would pass.

**Options:**
1. **Leave it.** Review holds it; a wrong frontend almost always breaks the build. Cost: none. Risk: the one real hole (a look-alike under another name) stays open.
2. **lint-pins.sh checks the frontend name.** The `# syntax=` line of a definition must name `dhi.io/build` (or a name read from one place, e.g. the policy file, so a fork can change it). Cost: one test-first slice. It fits cluster 3.12 (F5, F6, F7: the definition lints), which already reopens lint-pins.sh. Risk: low.

**Decision:** [ ] 1  [ ] 2   Notes:

## F41: CONVENTIONS.md still says the drill definition declares a none proof

**In short:** A "none proof" is an entry saying an image has no functional test on purpose, with a reason. CONVENTIONS.md says the reference catalogue declares one, for the drill definition. The drill definition was retired, and the policy file now declares none.

**Today:**
- docs/CONVENTIONS.md:222-226: "The reference instance declares one: the drill definition of task 16.2".
- catalogue-policy.yaml:107-111: the drill definition declared one "until its retirement (task 16.16, LOG 2026-11-07)"; the map is `proofs: {}`.
- `ls image/`: seven directories, no drill-app. docs/CONVENTIONS.md:201-202 already says "activates all seven".

**Who is affected:** A reader of the active-set section.

**Options:**
1. **Docs only.** CONVENTIONS.md:222-226 says the reference instance declared one (the drill definition) until task 16.16 and declares none today. Can ride in cluster 3.15 (F28 rewrites CONVENTIONS.md's rule markings) or 3.17 (documents). Cost: one sentence.
2. **Leave it.** The policy file is right; the sentence is history. Risk: a fork reading the conventions looks for an entry that does not exist.

**Decision:** [ ] 1  [ ] 2   Notes:

## F42: The builder contract says nothing downstream reads a definition; several steps do

**In short:** The manual describes a "builder contract": a fork could swap the build backend, because downstream steps read only the outputs (the image digest and its SBOM), never the definition file. In fact several steps read the definition's `image:` (the published name) and `tags:` fields. A fork's new backend must keep those fields readable, and the contract does not say so.

**Today:**
- docs/user-manual.md:1601-1609: "Downstream reads outputs only ... None of them reads a definition to learn about an image."
- scripts/compile-vex.sh:79-82: the VEX product name comes from the definition's published repository.
- scripts/enumerate-catalogue.sh:10-11, :57-64: repositories and supported tags from `image/*/image.yaml`.
- scripts/scan-image.sh:53-54: the exception file is keyed by the definition name.
- .github/workflows/rescan.yml:814-824: the page's definition list reads `image:` and tags.
- scripts/check-inactive-digests.sh:78-79 and scripts/check-authenticity.sh:90-92 loop over definitions.

**Who is affected:** A fork swapping the backend. Nobody running this catalogue.

**Options:**
1. **Docs only: name what the contract also needs.** The contract's input is the definition directory, and three of its fields are read downstream: the directory name, `image:` and `tags:`. One paragraph in the manual. Risk: none.
2. **Make the planes read outputs only.** Every step listed above gets its names and tags from the registry or the attestations instead. Cost: many slices across the rescan, the VEX compiler and the scan; far more work than the finding is worth.
3. **Leave it.** Risk: a fork learns it the hard way.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F43: The manual's list of validate checks is incomplete and out of order

**In short:** The manual says the validate job runs "in order" a list of seven or eight checks. The job runs many more, in a different order. The scripts table further down the same manual does list them.

**Today:**
- docs/user-manual.md:323-336: "runs, in order": yamllint, lint-pins.sh, the link check, the Kyverno self-tests, lint-accepted-risk.sh, lint-vex-product.sh, the unit tests, the Renovate validator.
- validate.yml also runs: chart pins and compat (:29), the revocation schema (:37), lint-accounts (:63-64), render-verification --check (:89-90), lint-workflow-policy (:92-93), the release switches (:98-99), the step-condition lints (:106-107, :113-114), the active-set lint (:122-134), render-tracking --check (:139-140), lint-probes (:147-148), the VEX LOG citations (:197-198), the ledger lint (:202-203), the provenance suite (:296-304). lint-vex-product runs at :192-193.
- docs/user-manual.md:1375-1379: the local block "exactly as validate runs it" lists three lints and the unit tests.
- docs/user-manual.md:1727: the Req 1 row names lint-pins.sh, the frontend compile and verify-arch-pins.sh.
- docs/user-manual.md:1666-1678: the scripts table lists the other lints.

**Who is affected:** A reader reproducing validate locally, who would skip most checks.

**Options:**
1. **Docs only: write the full list in order.** The battery and the local block list every step as validate.yml has them. Cost: docs only. Risk: the list drifts again with the next added lint (cluster 3.15 and 3.16 add several).
2. **Docs only: drop the "in order" claim and point to the source.** The battery names the kinds of check and points to validate.yml and the scripts table; the local block becomes a short loop over the scripts the job runs, or says "see validate.yml". Cost: docs only. Risk: less to read in one place.
3. **A drift check.** The local block is rendered from validate.yml and checked like render-verification.sh --check. Cost: two slices; more than the finding is worth.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F44: Only the version part of a tag is checked

**In short:** Each image gets three tags such as `13`, `13.1` and `13.1.3`, each followed by the base OS (`-alpine3.23`) and maybe a variant. The lint checks only that a tag starts with the right version. The OS part, the variant, the number of tags and their order are not checked, yet the build takes the last tag as the full release tag.

**Today:**
- scripts/lint-pins.sh:244-250: a tag passes if it equals the major, minor or full version, or starts with one of them followed by "-".
- scripts/refresh-definition.sh:119-120: the OS segment is the literal `alpine3.23`, compared with nothing.
- .github/workflows/build.yml:380-382: "The full release tag is the third of the definition's three tags", taken with `tail -n 1`.
- docs/CONVENTIONS.md:9-15: the tag shape `<semver>-<os><osver>[-<variant>]` and the two alias tags.
- The review's probe (`13-debian12-totally-wrong` passes) was not repeated here; the code above has no OS check.
- **Decided fix that covers it:** F28's disposition (cluster 3.15) adds "the full release tag shape (lint-pins.sh)" to CI, and F28's finding cites the same lines (lint-pins.sh:242-252).

**Who is affected:** A base bump or a reordered tag list would publish tags whose OS part lies, or make the comparator read an alias tag as the release tag.

**Options:**
1. **Covered by F28's fix, nothing more.** Cluster 3.15's lint-pins.sh slice checks the full release tag shape. Cost: none beyond F28. Risk: "shape" may be read as the one full tag only, leaving count and order to chance.
2. **Covered by F28's fix, with its scope written down.** The F28 slice is written to check, for each definition: exactly three tags; major, major.minor, full version in that order (so build.yml:382 reads the right one); the OS segment equal to the definition's base; the variant suffix equal to the directory's variant. Cost: one more test case inside the same slice. Risk: low.
3. **Leave it.** Risk: as above; F28 is decided, so this is only a choice about scope.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F45: Two publish reasons publish without showing what changed in the package set

**In short:** A nightly rebuild publishes when its package set differs from the published one, and the run then shows the difference (the "diff"). For two other reasons to publish (the platform list differs, or the published SBOM cannot be read) the script names the reason and stops without any diff. With several platforms it also stops at the first unreadable one.

**Today:**
- scripts/package-set-diff.sh:128-133: `different()` writes the verdict, prints one line with the reason and exits.
- :152-155 `platform-set-differs` and :174-177 `attestation-unreadable` call it before any diff.
- :183-187: the diff is printed only when a readable published set differs.
- :38-43: the header says these cases publish "with the reason named".
- .github/workflows/build.yml:414-420: the pushed image comes from a second build step, which the comment (:418-419) calls a cache replay of the compared one. Not verified whether the two can differ.

**Who is affected:** The owner reading a publish summary. No consumer.

**Options:**
1. **Leave it.** The reason is named; in the unreadable case there is no published set to compare with. Risk: none in behaviour.
2. **Show the diff for the shared platforms.** For `platform-set-differs`, diff the platforms both sides have; for `attestation-unreadable`, keep looping and name every unreadable platform, diffing the readable ones. Cost: two test-first slices. Risk: low; the verdict stays "different".
3. **Narrow Req 2.16.** "Report its package-set difference where both sets can be read, and the reason otherwise." Docs only.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F46: The tag step moves every tag before it checks any

**In short:** At the end of a release, the tags (`13`, `13.1`, `13.1.3`) are moved to the new, signed image. The code moves all of them in one call, then reads each back and stops at the first one that points elsewhere. The manual says a mismatch leaves the tags untouched; in fact they have all moved by then.

**Today:**
- .github/workflows/build.yml:1229-1230: one `docker buildx imagetools create` with every tag.
- build.yml:1231-1238: each tag read back; a mismatch prints an error and exits 1.
- docs/user-manual.md:502-504: "any mismatch is a red run with the tags untouched".
- docs/lanes.md:579 and :602 draw it correctly ("every tag has already moved").
- A single-source create copies the index unchanged, so a mismatch is not expected (the review's reading; not measured here).

**Who is affected:** In the mismatch case, consumers would pull a digest nothing signed under the tag until the next release. The case has not been seen.

**Options:**
1. **Docs only.** The manual says what lanes.md says: the check runs after the tags move, so a mismatch is a red run with the tags moved, and the error names the tag. Cost: one sentence. Risk: none added.
2. **Check before moving.** Hash the manifest that `imagetools create --dry-run` would push and compare it with the signed digest first, then move the tags. Cost: one or two slices. Risk: the comment at build.yml:1232-1233 warns that a local re-hash of pretty-printed bytes is not the registry's answer, so a false red is possible; this needs a measurement first.
3. **Roll back on mismatch.** Record each tag's old digest, and on a mismatch put the tags back. Cost: two or three slices for a case never seen. More work than the finding is worth.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F47: The rescan's switch step cannot fail on a malformed switch

**In short:** The daily rescan reads two switches from the policy file (is the page on, which provenance mode) through one reader script. The step's comment says a malformed switch fails there by name. It cannot: the reader runs inside `echo "page=$(...)"`, and the shell ignores a failure inside such a substitution. The step writes an empty value, the page is quietly off and the provenance check runs as `report`.

**Today:**
- .github/workflows/rescan.yml:97-98: the comment "a malformed switch fails here by name (D3)".
- rescan.yml:102-104: `set -euo pipefail`, then `echo "page=$(scripts/release-policy.sh . page)"`; the exit of the substitution is lost to `echo`.
- rescan.yml:1043: the page job runs only when `page == 'true'`, so an empty value skips it with the run green.
- rescan.yml:711-716: an empty mode is not `off` and not `required`, so `check=report`; then rescan-status refuses `--provenance` without a mode (triage/rescan/cmd/rescan-status/main.go:202-203), so the status step fails, not the switches step.
- validate.yml:98-99: every PR refuses a malformed value, so only a change that skips validate (the admin bypass) reaches the rescan with one.
- docs/lanes.md:755 records it as an open item.

**Who is affected:** The owner: the page silently off, and a red run named at the wrong step.

**Options:**
1. **Fix the step.** Read each switch into a variable first (`page=$(scripts/release-policy.sh . page)` on its own line, where `set -e` does stop the step), then write the output. Cost: one test-first slice (a probe with a malformed policy, or a check in lint-rescan-steps.sh that no `$(...)` sits inside an `echo` in that step). Risk: none; a malformed switch then fails the rescan early, by name.
2. **Docs only.** The comment says what lanes.md:755 says. Risk: the page can still go dark silently after a bypass.
3. **Leave it.** validate holds the value on every PR.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F48: The release-step lint does not see continue-on-error

**In short:** A lint makes sure no release step can run after a failed release-time scan, by checking each later step's `if:` condition. A step can also escape a failure with `continue-on-error: true`, and the lint does not look at that key. Today the release would still stop at the next step, because that step needs the scan's report file.

**Today:**
- scripts/lint-release-steps.sh:45-55: only `if:` is read, against `always()`, `failure()`, `!cancelled()`, `success() ||`.
- .github/workflows/build.yml:972: the scan step `id: relscan`; no `continue-on-error` on it today (a grep finds it only at :739 and :775, the PR-side govulncheck evidence steps).
- build.yml:1046-1048: a later step runs `trivy convert` on the scan's report, so a missing report fails there. Not verified by a run.

**Who is affected:** Nobody today. The lint is weaker than its rule.

**Options:**
1. **The lint also refuses `continue-on-error`** on the scan step and every step after it. Cost: one test-first slice in an existing lint and its suite. Risk: none.
2. **Leave it.** The data dependency holds the rule. Risk: a later change that removes the dependency (e.g. a step that tolerates a missing report) would open the gap with the lint green.

**Decision:** [ ] 1  [ ] 2   Notes:

## F49: The manual's cron table names one publish reason of several

**In short:** The manual's table of scheduled runs says the nightly rebuild publishes "for every definition whose package set changed". The code also publishes when nothing is published yet, when the published SBOM cannot be read, when the platform list differs, and always under the `always` policy. The nightly section of the same manual says this correctly.

**Today:**
- docs/user-manual.md:619: "Fresh digests for every definition whose package set changed".
- docs/user-manual.md:309: "the nightly rebuilds everything and publishes on change".
- scripts/package-set-diff.sh:38-43: the reasons `package-set-differs`, `no-published-digest`, `attestation-unreadable`, `platform-set-differs`; :137-139 the no-published-digest case.
- .github/workflows/build.yml:406-411: publish is true unless the policy is `on-change` and the verdict is `equal`.
- docs/user-manual.md:509-518: the nightly section names the other reasons.

**Who is affected:** A reader of the cron table.

**Options:**
1. **Docs only.** The two table cells say "publishes unless the package set is proven equal (see the nightly)", which is the rule in build.yml:406-411. Cost: two cells.
2. **Leave it.** The nightly section is right a few hundred lines away.

**Decision:** [ ] 1  [ ] 2   Notes:

## F50: Decision 6 says attestations use --recursive, and cites retired criteria

**In short:** Design Decision 6 says the release signs and attests "each (`--recursive`)". Only the signature uses `--recursive`; each attestation is made explicitly for each target. The same decision cites Req 6.36, which is retired, and Req 2.20, whose number now means something else.

**Today:**
- .specs/dhc-catalogue-mvp/design.md:164-165: "sign the index and every platform manifest and attest to each (`--recursive`; ...)".
- .github/workflows/build.yml:1101: `cosign sign --yes --recursive`; :1083-1087 the comment says attestations are made per target "rather than relying on --recursive"; :1107-1125 one `cosign attest` per reference.
- docs/lanes.md:600 says it correctly.
- design.md:143 and :161 cite Req 6.36; .specs/dhc-catalogue-mvp/requirements.md:38 lists 6.36 as retired.
- design.md:180 cites Req 2.20 for "scan every platform manifest"; requirements.md:90 (2.20) is now about which signatures and attestations count toward 2.10.

**Who is affected:** A reader of the design.

**Options:**
1. **Docs only: correct in place.** design.md:165 says `--recursive` for the signature, explicit per-target attestations; the citations point to today's criteria. Cost: a few lines (the right criterion numbers looked up when the fix is written).
2. **Docs only: add an "as built, corrected" note** under the decision, the pattern design.md:317-322 already uses for D3, and leave the original text as the record of what was decided. Cost: one short paragraph.
3. **Leave it.** The decision is dated history; lanes.md and the code are right.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F51: Decision 6 still says workflows read the switches with yq

**In short:** Decision 6 says workflows read the release switches "at run time with `yq`". Since a later correction they go through one reader script, `release-policy.sh`, and the correction note in the same decision says so. Only the first sentence was not updated.

**Today:**
- .specs/dhc-catalogue-mvp/design.md:256: "Workflows read the switches at run time with `yq`".
- .github/workflows/build.yml:226-231 and :252, rescan.yml:103-104: `scripts/release-policy.sh`; build.yml:225 still uses yq for the registry.
- design.md:317-322: the D3 correction says the switches "now come through one reader, `scripts/release-policy.sh`".

**Who is affected:** A reader of the design who stops before the correction.

**Options:**
1. **Docs only.** design.md:256 gains "(since D3: through `release-policy.sh`, see below)". Cost: one clause.
2. **Leave it.** The correction is in the same decision, a few dozen lines on.

**Decision:** [ ] 1  [ ] 2   Notes:

## F52: The manual's artifact list calls BuildKit provenance the verifiable link and leaves out the SLSA statement

**In short:** Each image ships two provenance records: BuildKit's own (attached by the build, verified by no policy) and the SLSA statement from GitHub's provenance service (signed, checked by the recipe). The manual's list of what ships with an image presents BuildKit's as "what connects the SBOM's claims to verifiable materials" and does not list the SLSA statement. The same manual, the README and SECURITY.md say no policy verifies BuildKit's.

**Today:**
- docs/user-manual.md:206-209: "Provenance (BuildKit, `mode=max`) ... This is what connects the SBOM's claims to verifiable materials".
- docs/user-manual.md:34: "BuildKit provenance" in the overview.
- docs/user-manual.md:154-158 and :183, README.md:102-103, SECURITY.md:151-153: BuildKit provenance is supplementary, no policy verifies it; the SLSA statement is what the recipe verifies.
- .github/workflows/build.yml:1169-1187: the SLSA statement (attest-build-provenance, then stored beside each digest), unless the mode is `off`.
- docs/user-manual.md:1508 onward: the trust-chain section.
- **Related decided fix:** F37 (cluster 3.2) makes SECURITY.md's SLSA claim follow the provenance mode (L1 under off and report rests on BuildKit's record, L2 under required) and adds the L1 inspect step to "How to verify it". It does not name user-manual.md:206-209, so this list is not covered by it, but it must say the same thing.

**Who is affected:** A consumer choosing what to verify.

**Options:**
1. **Docs only, in cluster 3.2.** The list gets two items: BuildKit provenance (always attached, what the L1 claim rests on, no policy verifies it) and the SLSA statement (when the mode is not `off`, signed, what the recipe verifies), worded to match F37's per-mode text. Cost: one paragraph, in the pull request that already rewrites these claims.
2. **Docs only, now and alone.** The same edit in the documents cluster (3.17). Risk: written before F37's wording exists, it may need a second edit.
3. **Leave it.** Risk: the one list a consumer reads first points at the record nothing verifies.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F53: Decision 10 says the manual's recipe runs daily; the README's copy is what runs

**In short:** The consumer recipe (the commands a user runs to verify an image) appears in both the README and the manual, rendered from one source and held equal by a drift check. Decision 10 says the daily test runs "the manual's" recipe; it runs the README's. The two are the same text today, so this is wording only.

**Today:**
- .specs/dhc-catalogue-mvp/design.md:642-643: "the manual's consumer recipe runs verbatim daily".
- .github/workflows/rescan.yml:552: `consumer-smoke.sh --root . --readme README.md`.
- scripts/render-verification.sh:14-16, :50: both README.md and docs/user-manual.md are rendered; validate.yml:89-90 runs `--check`.
- "Verbatim" is F90; the pipefail point is F11 (decided, cluster 3.2: the smoke test drops its own `-o pipefail` so it runs the recipe as published).

**Who is affected:** Nobody in behaviour.

**Options:**
1. **Docs only, with F90 in cluster 3.2.** design.md:642 says "the README's consumer recipe (rendered with the manual's from one source, held equal by the drift check) runs daily", and the word "verbatim" follows whatever F90 decides. Cost: one sentence.
2. **Leave it.** The copies are byte-identical and the drift check keeps them so.

**Decision:** [ ] 1  [ ] 2   Notes:

## F54: The documents say every built-in Renovate manager is off; two are on

**In short:** Renovate "managers" are the parts that find dependencies in files. The design, the conventions and the manual say every built-in manager is disabled. Two are on, on purpose (`github-actions` and `gomod`, review D4), and the same documents say so in other places.

**Today:**
- renovate.json5:12: `enabledManagers: ["custom.regex", "github-actions", "gomod"]`; :6-11 explain the two built-ins.
- .specs/dhc-catalogue-mvp/design.md:112-113: "custom regex managers **only** (every built-in manager disabled ...)".
- docs/CONVENTIONS.md:269-270: "every built-in manager disabled".
- docs/user-manual.md:754: "every built-in manager is disabled"; :73 "custom regex managers only"; :312 "over the custom managers".
- The right statements: design.md:130, CONVENTIONS.md:92-94, user-manual.md:1692-1694.

**Who is affected:** A reader of the design and conventions.

**Options:**
1. **Docs only, in cluster 3.13 (Renovate).** The five places say "custom regex managers, plus the built-in github-actions and gomod managers (review D4)". Cluster 3.13 (F12, F13, F14) already edits Renovate's rules and their documents. Cost: five short edits.
2. **Docs only, in the documents cluster (3.17).** Same edit, separate pull request.
3. **Leave it.** Risk: a reader concludes Actions and Go modules are untracked.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F55: lanes.md draws a refused refresh as a dead end; Renovate still opens the pull request

**In short:** After Renovate bumps a version, a script rewrites the fields derived from it, but first checks the upstream's authenticity signal and refuses if it fails. The lane diagram draws a refusal as "nothing written", a dead end. That is true of the script, but Renovate's own version edit is already on the branch, and Renovate opens the pull request anyway. That pull request then fails validate, so nothing reaches a consumer.

**Today:**
- docs/lanes.md:80: "a failed check writes nothing"; :98-99: "Refused by name, nothing written".
- scripts/refresh-definition.sh:73-94: the refusals, all before the first write at :106.
- docs/CONVENTIONS.md:297-300: "a postUpgradeTask that refuses still leaves Renovate free to open the PR carrying the manager's partial edit".
- The Renovate source the review cites (branch/index.js:458-470, :755-790) is not in the worktree: not verified here. **Since the review, seen live:** F12's disposition records the debug run of 2026-11-24: for #441 and #442 the refresh command exited 1 and Renovate still raised the pull request "with lock file errors" and an "Artifact update problem" comment. That is this behaviour, measured.

**Who is affected:** A reader of the lane, who may expect no pull request after a refusal.

**Options:**
1. **Docs only, in cluster 3.13.** The two nodes say "Refused by name; Renovate still opens the pull request with its version edit and an artifact-update warning, and validate's coherence lint fails it". Cost: two diagram labels and one sentence.
2. **Leave it.** CONVENTIONS.md already admits it.

**Decision:** [ ] 1  [ ] 2   Notes:

## F56: The README half of the compat decision is unchecked

**In short:** A "compat variant" is an image with a shell added for a chart that needs one; using it needs a recorded decision. Req 4.5 asks for the decision both as chart metadata and in the chart's README. The lint checks the metadata (dates, the variant). Nothing checks the README, and the `issue` field takes any text.

**Today:**
- scripts/lint-compat.sh:43-60 onward (to :109): reads chart.yaml and the definitions only.
- chart/chart.schema.yaml:35: `issue: str()`, any string.
- chart/valkey/README.md:71 onward: the decision section. **Changed since the review:** the section now runs to :138 (the review said :71-127); :128-138 add the re-decision of 2026-11-23.
- The review's probes (README emptied, `issue: "n/a"`, both pass) were not repeated here; the code above reads neither.
- **Related decided fix:** F28 (cluster 3.15) marks every rule in CONVENTIONS.md as checked or "held at review", and keeps README deviations held at review.

**Who is affected:** The owner: a second compat variant could ship with no written reasoning. One variant exists today and is documented.

**Options:**
1. **Held at review, marked by F28's fix, nothing more.** The README half is written in CONVENTIONS.md as held at review, like the README deviations F28 already keeps at review. Cost: none beyond F28's marking.
2. **Schema only.** `issue:` must be a URL (a yamale regex). Cost: one small slice. Catches "n/a", not an empty README.
3. **lint-compat checks the README too.** The chart's README must have a "Compat-variant decision" section naming the variant, and `issue:` must be a URL. Cost: two test-first slices. Risk: a heading-text check is brittle against a rewording.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F57: cert-manager's CRD install flag is a deviation the README does not list

**In short:** cert-manager needs its CRDs (the custom resource types it defines) installed. The e2e test installs the chart with `--set crds.enabled=true`. The hardened overlay file does not set it, the README's deviations table does not list it, and the README's and manual's install commands leave it out. A consumer following the README gets a cert-manager without its CRDs, a setup the e2e never tests.

**Today:**
- test/e2e/components_test.go:30-31: "The chart ships CRDs off by default; the issuance probe needs them", `ExtraArgs: --set crds.enabled=true`; passed on at test/e2e/install_test.go:39.
- chart/cert-manager/config/values-hardened.yaml: no `crds` key (grep).
- chart/cert-manager/README.md:5-7 "All deltas live in config/values-hardened.yaml"; :11-16 the command without the flag; :25-31 the deviations table without it.
- docs/CONVENTIONS.md:353 "All deltas live in `chart/<name>/config/values-hardened.yaml`"; docs/user-manual.md:223-228 the command without the flag.
- **Related decided fix:** F28 (cluster 3.15) adds a CI check that chart deltas live only in values-hardened.yaml; as decided it limits the chart directory's files, so it would not see a flag in the e2e Go code. Not covered.

**Who is affected:** A consumer installing cert-manager from the README.

**Options:**
1. **Move the setting into the overlay.** `crds.enabled: true` goes into config/values-hardened.yaml with a deviations row; the e2e drops its ExtraArgs, so the test installs exactly what the README says. Cost: one slice (the e2e change; the chart render and Kyverno gate then also see the CRDs). Risk: the rendered output now includes CRD objects for the Kyverno gate (chart.yml); not measured whether any policy objects to them.
2. **Docs only.** The deviations table, the README command and the manual's command gain the flag, with the reason from components_test.go:30. Cost: docs only. Risk: the rule "all deltas live in the overlay" stays untrue, and F28's check cannot see it.
3. **Leave it.** Risk: the consumer path differs from the tested one.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F58: Two cases skip the daily compat-lapse report

**In short:** The daily rescan reports each compat decision whose review-by date has passed. In two cases it reports nothing: when the active-set read refuses, the script exits before the compat loop, yet the summary shows "0 lapsed"; and when a chart.yaml does not parse, that chart is skipped with no message. Validate refuses both inputs on any pull request, so they reach main only by a direct push.

**Today:**
- scripts/check-authenticity.sh:43: `set -uo pipefail` (no `-e`); :53 `active=$(active_definitions "$ROOT") || exit $?`, before the compat loop at :150-168.
- .github/workflows/rescan.yml:459-465: the step counts lapsed records in the jsonl (empty after an early exit, so 0) and :484 exits with the script's code, so case 1 is a red step; :956 the summary still prints "0 lapsed compat review-by date(s)".
- check-authenticity.sh:154-160: a chart.yaml that does not parse makes Python fail, `review_by` is empty, and `continue` skips the chart with no `::error` line (Python's traceback goes to the log).
- The review's probe was not repeated here.

**Who is affected:** The owner's daily view, on the day of a bad direct push.

**Options:**
1. **Report "not evaluated", never zero.** A chart.yaml that does not parse records a refusal (an `::error` naming the chart, counted as not measured); when the script exits early, the summary prints "compat dates not evaluated" instead of 0. Cost: two test-first slices. Risk: none.
2. **Leave it.** Validate refuses both inputs; case 1 is already a red run with the reader's message.

**Decision:** [ ] 1  [ ] 2   Notes:

## F59: CONVENTIONS.md says there is no kyverno binary in the devcontainer

**In short:** CONVENTIONS.md says Kyverno policy tests run only in CI because the devcontainer has no kyverno binary, and that the repository's CLAUDE.md records this. The devcontainer does have kyverno (an older version than CI's pin), and CLAUDE.md says kyverno installs fine.

**Today:**
- docs/CONVENTIONS.md:396-399: "(no kyverno binary in the devcontainer: an operating convention, recorded in the repository's CLAUDE.md ...)".
- /usr/local/bin/kyverno exists in this container; /workspace/.devcontainer/Dockerfile:141 sets `KYVERNO_VERSION=1.18.2`, :152 installs it. (The Dockerfile is the workspace's, outside this repository.)
- scripts/install-tool.sh:62: CI's pin is `KYVERNO_VERSION="1.19.2"`.
- CLAUDE.md:31: "Tools like kyverno/kind/trivy install fine from GitHub releases."
- F16's measurement (2026-11-24) was made with kyverno 1.18.2, the devcontainer's, not CI's 1.19.2.

**Who is affected:** A contributor deciding whether to run policy tests locally.

**Options:**
1. **Docs only.** CONVENTIONS.md says policy tests run in CI with the pinned kyverno (install-tool.sh), and can be run locally with `scripts/install-tool.sh kyverno` (the version CI uses); the devcontainer's copy may lag. Cost: two sentences.
2. **Docs only, plus aligning the devcontainer.** As 1, and the workspace's Dockerfile moves to 1.19.2. That file is outside this repository, so it is a workspace change, not a change in this pull request series.
3. **Leave it.**

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F60: The hardened-app README says the image is private

**In short:** The hardened-app chart's README says installing it "needs the private image". The packages have been public since 2026-08-13.

**Today:**
- chart/hardened-app/README.md:22: `helm install hardened-app chart/hardened-app # deploy (needs the private image)`.
- .github/workflows/e2e.yml:161-165: "The packages are PUBLIC since the 2026-08-13 go-live".
- .specs/dhc-catalogue-mvp/requirements.md:14: images "remained private until the public release on 2026-08-13".
- Live visibility is owner-side, asserted daily by check-visibility.sh (not read here).

**Who is affected:** A consumer who may think they need credentials.

**Options:**
1. **Docs only.** The comment drops "(needs the private image)". Cost: one line.
2. **Leave it.**

**Decision:** [ ] 1  [ ] 2   Notes:

## F61: The none-proof report is not printed on every validation run

**In short:** An image with no functional test declares a "none proof" with a reason, and Req 5.9 says validate prints each one by name on every run, so the gap is never silent. The line is printed by the probe lint, which does not run when an earlier validate step fails (F39) or when the policy file is malformed. A reason written on several lines is printed only up to its first line. Today no none proof is declared, so nothing is hidden.

**Today:**
- scripts/lint-probes.sh:99: the line `lint-probes: <name>: proof none, <reason>`; the lint is the step at .github/workflows/validate.yml:147-148, after many others with no `if:` (F39).
- lint-probes.sh:48-57: a malformed active set or proofs map exits before any line is printed (red, by name).
- scripts/definition-lib.sh:220-221: entries printed one per line, tab-separated; lint-probes.sh:61-64 reads them line by line, so a newline in a reason splits it.
- catalogue-policy.yaml:111: `proofs: {}`.
- The claim "on every run" is in .specs/dhc-catalogue-mvp/design.md:980, :1000, :1277, :1706; docs/user-manual.md:451, :1208-1209, :1668; docs/CONVENTIONS.md:213-214; validate.yml:144-145; lint-probes.sh:25-26.

**Who is affected:** The owner's view of declared gaps, at the next onboarding. Every run that skips the line is already red.

**Options:**
1. **Leave it.** Vacuous today, and a run that skips the line is red for another reason.
2. **Follow F39, and refuse multi-line reasons.** If F39's option 2 is taken, the line prints after an earlier failure too; definition-lib.sh additionally refuses a reason containing a newline (one test-first slice). Without F39's option 2 this only fixes the multi-line case.
3. **Narrow the sentence.** Req 5.9 and the eleven places above say "on every validation run that reaches the probe lint". Docs only, but many places.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F62: A pull request changing only test/go.mod runs no e2e test, though the documents say a harness change smoke-tests

**In short:** When the e2e harness changes, the e2e workflow adds a smoke test on the simplest component. The pattern it uses matches the harness folders but not `test/go.mod` or `test/go.sum`, the files that pin the test suite's own dependencies (e2e-framework, Ginkgo, client-go). A pull request that bumps only those runs compile, vet and unit tests, and no cluster.

**Today:**
- .github/workflows/e2e.yml:87-91: "When the e2e harness itself changes ... smoke-test it"; the pattern `^\.github/workflows/e2e\.yml$|^test/(e2e|checks|install|harness)/`.
- e2e.yml:94-96 and :102: no names means `any=false` and the e2e job is skipped; :291-292 the gate accepts `skipped`.
- .github/workflows/validate.yml:360 onward: gofmt, vet, build and unit tests of the module.
- docs/user-manual.md:421-423 and docs/lanes.md:427: "a change to the harness itself smoke-tests".
- renovate.json5:12: the built-in `gomod` manager is on, so Renovate opens exactly these pull requests.

**Who is affected:** The suite's own dependencies can change on main without a live run.

**Options:**
1. **Widen the pattern.** `^test/go\.(mod|sum)$` joins the harness pattern, so such a pull request smoke-tests on the simplest component. Cost: one line; how it is tested is open (the selection is inline shell in e2e.yml; not verified whether any suite covers it). Risk: each test-module bump costs one kind run (minutes).
2. **Docs only.** The manual and lanes.md say a change to test/go.mod alone runs the module's unit tests, not a cluster. Risk: Renovate's gomod bumps to client-go reach main untested on a cluster.
3. **Leave it.**

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F63: design.md says e2e-framework creates the kind cluster; in CI the workflow does

**In short:** The design says the Go test library e2e-framework "provisions kind" (creates the test cluster). In CI the workflow creates the cluster with the kind command and the tests attach to it; the library creates it only on a local run.

**Today:**
- .specs/dhc-catalogue-mvp/design.md:1300: "e2e-framework provisions kind".
- .github/workflows/e2e.yml:147-151: `kind create cluster`, then `E2E_KUBECONFIG`.
- test/e2e/e2e_suite_test.go:70-74: with `E2E_KUBECONFIG` set, the suite attaches ("the workflow owns the cluster"); :75-89 locally, e2e-framework creates and destroys it.

**Who is affected:** A reader of the design.

**Options:**
1. **Docs only.** "In CI the workflow creates the kind cluster and the suite attaches; locally e2e-framework provisions it." Cost: one sentence.
2. **Leave it.**

**Decision:** [ ] 1  [ ] 2   Notes:

## F64: Nothing links a fix decision to a pull request

**In short:** Req 6.5 says a "fix" decision (fix a finding by bumping or rebuilding) is carried out through a pull request. No file records a fix decision or which pull request carried it out. The issue has an unticked box, and the issue closes when the attested SBOMs show the finding gone, whatever the route.

**Today:**
- triage/rescan/report.go:292: the issue body's box "- [ ] If a fix is warranted, open a version-bump / rebuild PR."
- .github/workflows/rescan.yml:231-233 onward: the lifecycle closes issues on evidence (the attested SBOMs).
- renovate.json5:342-355: the fix lane is Renovate configuration (separate minor and patch pull requests for grafana).
- .github/workflows/build.yml:914: the gate's error names "fix (version bump, Req 6.5)" as one way out.

**Who is affected:** The owner's audit trail. A process criterion: every change to an image reaches main through a pull request anyway (the ruleset).

**Options:**
1. **Leave it.** The ruleset makes every change a pull request, and closure is graded on evidence, which is stronger than a link. Cost: none.
2. **Narrow Req 6.5.** "A fix decision is carried out by a version-bump or rebuild pull request; the issue closes on the attested evidence" (no link required). Docs only.
3. **Record the link.** The issue (or a LOG line) names the pull request, and the lifecycle's close comment quotes it. Cost: two or three slices across the reporter and the lifecycle; more than the finding is worth.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F65: Only files named .trivyignore* count as Trivy ignore files, and temp/ and node_modules/ are skipped at any depth

**In short:** Req 6.12 forbids any Trivy ignore file (a file that tells the scanner to hide findings) outside the accepted-risk lane. The lint finds them by name only (`.trivyignore*`) and skips every folder named `temp` or `node_modules`. A Trivy ignore file can have any name, and Trivy can be pointed at one from a config file. The gap was raised in the review of 2026-08-04 and never closed. Nothing hands Trivy such a file today.

**Today:**
- scripts/lint-accepted-risk.sh:40-42: `find` prunes `.git`, `node_modules`, `temp` (any depth) and the lane, then matches `-name '.trivyignore*'`.
- .gitignore:5 and :14: temp/ and node_modules/ are ignored, so such a file is committed only with `git add -f`.
- scripts/scan-image.sh:53-54: only the lane file is passed as `--ignorefile`.
- .specs/dhc-catalogue-mvp/requirements.md:172 (6.12): "IF a Trivy ignore file exists outside triage/accepted-risk/ THEN ... fail validation".
- triage/README.md:109-111: "a file by that name anywhere in the repo fails the lint"; docs/CONVENTIONS.md:427-428: "rejects any Trivy ignore file living anywhere else".
- docs/archive/reviews/2026-08-04-req6-consistency.md:286-289: finding 3.7, the same gap.
- The review's probes (a root `trivy.yaml` naming `ignorefile:` passes) were not repeated here. That Trivy reads `trivy.yaml` from the working directory by default is Trivy's documented behaviour, not verified offline here.

**Who is affected:** Latent.

**Options:**
1. **Close it by what Trivy reads.** The lint stops pruning temp/ and node_modules/ (only .git and the lane), refuses a `trivy.yaml`/`trivy.yml` that sets an ignore file, and refuses any `--ignorefile` or `ignorefile:` in workflows and scripts other than the lane path in scan-image.sh. Cost: two test-first slices. Risk: a false hit on a legitimate mention in prose (limit the search to workflows, scripts and Trivy config files).
2. **Drop the pruning only.** One slice; the by-name rule then holds everywhere, the other-name hole stays.
3. **Narrow the documents and the requirement.** Req 6.12 and the two documents say "a file named .trivyignore*", and review holds other names. Docs only.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F66: The LOG citation is checked for existence, not for its evidence

**In short:** A VEX statement saying "the vulnerable code is not in the execute path" must cite its evidence in triage/LOG.md. The lint checks only that the cited heading exists. A statement citing an unrelated heading passes.

**Today:**
- scripts/lint-log-anchors.sh:63-72: `resolve()` checks a slug or a date against the headings; :103-127 for every statement, some citation must resolve.
- Six statements carry `vulnerable_code_not_in_execute_path` (grep): triage/vex/CVE-2026-100349, -100351, -100352, -100353, -42151, -84445.
- The review's probe was not repeated here.
- **Decided fix that covers part of it:** F22 (cluster 3.9): the LOG entry behind every `vulnerable_code_not_in_execute_path` statement names its evidence kind (`govulncheck`, `function-table` or `structural`), lint-log-anchors.sh refuses a statement without one, and the six existing entries get their kind. So after F22 the lint reads the cited section, not only its heading.

**Who is affected:** A reviewer relying on the citation.

**Options:**
1. **Covered by F22's fix, nothing more.** The cited entry must carry an evidence kind; that it is about this CVE stays with review.
2. **F22's fix, plus the CVE id.** In the same reader, the cited section must also name the statement's CVE id (or its alias). Cost: one more test-first slice in cluster 3.9. Risk: a LOG entry that names the CVE only through a GHSA alias; run the check over the six statements first.
3. **Leave it.** F22 is decided; this only chooses whether to add the CVE check.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F67: "Never cite a module-level result" is not enforced

**In short:** govulncheck (Go's vulnerability checker) reports at three levels: symbol (the vulnerable function is called), package, or module only (it could not tell). Req 6.16 says a module-level result counts as "not measured" and is never cited as evidence. The report renders it that way, but nothing checks that a statement does not cite one.

**Today:**
- scripts/govulncheck-report.sh:19-23: module-level is "not measured", "Req 6.16 forbids citing it"; :53 the level names; :60-62 the rank; :73-74 collapse to the most resolved answer.
- No lint reads a statement against govulncheck levels (lint-log-anchors.sh:103-127 checks citations only).
- The review's probe (a statement saying "module level only" passes both lints) was not repeated here.
- **Decided fix that covers it:** F22 (cluster 3.9) gives every not-in-execute-path statement an evidence kind in its LOG entry (`govulncheck`, `function-table`, `structural`) and lint-log-anchors.sh refuses a statement without one.

**Who is affected:** A reviewer.

**Options:**
1. **Covered by F22's fix, with the kind defined.** F22's slice defines the `govulncheck` kind as a symbol- or package-level result, and the LOG entry states the level; a module-level result has no kind, so it cannot be cited. Cost: a sentence in F22's definition and one test case.
2. **Covered by F22's fix, nothing more.** The kind is named; whether a `govulncheck` entry rests on a module-level result stays with review.
3. **Leave it.**

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F68: A dead exception is not reported when a live sibling shares its id and statement

**In short:** An accepted-risk exception that suppresses nothing is "dead" and should be reported (Req 6.26). The report treats an entry as live if any suppression carries the same CVE id and statement text; it does not compare paths. Two entries with the same id and statement but different paths would hide a dead one. Today no two entries share both.

**Today:**
- scripts/accepted-risk-report.sh:76-79: "An entry is live if some suppression carries both its id and its statement", `applied = {(cve, statement)}`; :81-91 the report.
- triage/accepted-risk/grafana.yaml: 16 entries; three ids appear three times each, always with different statements (counted here with PyYAML), so no shared pair today.
- The lint for 6.25 does not forbid a shared pair (the review's reading; not re-probed here).

**Who is affected:** Latent: the owner's view of stale exceptions.

**Options:**
1. **Make the pair unique.** lint-accepted-risk.sh refuses two entries in one file with the same id and statement, so the report's key is exact. Cost: one test-first slice. Risk: none for today's file.
2. **Compare paths in the report.** An entry is live only when a suppression of its pair hit one of its paths. Cost: one or two slices. Risk: path matching must agree with how Trivy matches paths.
3. **Leave it.** Latent.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F69: "Attested" on the page means today's document was compiled, and a skipped digest shows "not attested" though it is

**In short:** The catalogue page shows each digest as "attested" or "not attested". "Attested" is drawn when today's compiled OpenVEX document exists, not when an attestation was read from the registry. In practice a failed attestation withholds the whole page that day, so the page never shows "attested" wrongly. The opposite case does happen: a digest whose scan failed today is drawn "not attested", although yesterday's attestation is still on it.

**Today:**
- triage/rescan/page.html.tmpl:55: "attested" when `.Document` is set; triage/rescan/status.go:403 sets `Document: d.Document != nil`.
- triage/rescan/cmd/internal/inputs/inputs.go:69-83: `Document` is loaded from the compiled `out/*.openvex.json` in the re-attestation folder.
- scripts/reattest.sh:241 counts failures, :276 exits 1 on any; .github/workflows/rescan.yml:744, :792, :1043 chain the status and the page from that step's success.
- docs/user-manual.md:851-852: "Only the attested document is read, so the column says what the signed statement says."

**Who is affected:** A reader of the page, on a day a scan failed for one digest.

**Options:**
1. **Docs only.** The manual says what the column means: today's document for that digest; a digest not scanned today shows "not attested" even if an earlier attestation stands. Cost: two sentences.
2. **Draw the skipped case honestly.** For a digest skipped today, the page shows "attested earlier, not re-checked today" (from the re-attestation record). Cost: one or two slices in the status builder and the template.
3. **Leave it.** The same row already says "not scanned".

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F70: The "scanned without its VEX" safeguard can never trigger

**In short:** The rescan applies each digest's VEX document (the "not affected" decisions) when it scans. If compiling that document fails, the design says the digest is marked "unresolved, no VEX applied" and blocks every issue close. In fact the mark is set only by a report with an empty digest, which the code never writes: a failed compile writes no report, `|| true` lets the scan run without VEX, and the reporter can then file issues for findings a statement already covers.

**Today:**
- triage/rescan/cmd/internal/inputs/inputs.go:97-106: `VEXUnresolved` only when a compile report exists with an empty digest; triage/rescan/findings.go:50-53 uses it to block closes.
- .github/workflows/rescan.yml:161 and :191-192: the digest is always passed; the compile ends in `|| true`.
- scripts/compile-vex.sh:474-483: the report is written at the end, so a failed compile writes none.
- rescan.yml:189-190: the comment "every path writes a report".
- rescan.yml:645-648: the reporter reads all reports, with no fence for such a digest.
- rescan.yml:804 and :976-977: the guard and the summary row for "unresolved" are unreachable.
- The claim is in triage/README.md:193, docs/user-manual.md:564, :825, :1748.
- **Related decided fix:** F9 (cluster 3.3): a failed scan keeps being skipped and counted, and a final step fails the run naming each unscanned digest.

**Who is affected:** The owner. Low because validate's lints make a failing compile unlikely.

**Options:**
1. **Treat a failed compile as a failed scan.** Drop `|| true`: when the compile fails, that digest's scan is skipped and counted like a failed scan, so F9's final step names it and the run is red; with no report, the digest blocks closes and files no issues. Cost: one test-first slice in cluster 3.3. Risk: none found; the unreachable guard and summary row are then removed or reworded.
2. **Write the failure marker the design describes.** A failed compile writes a report with an empty digest, so `VEXUnresolved` fires as designed, and the reporter skips that digest. Cost: two slices (compiler, reporter fence). Risk: the scan still runs unsuppressed, wasted work.
3. **Docs only.** Remove the claim from the four documents and the comment. Risk: a failed compile can still file wrong issues.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F71: One failed re-attestation withholds the whole day's status, issue and page

**In short:** Each day the rescan re-attests every digest's OpenVEX document. If any one digest fails, the script exits 1, and the status, the status issue and the page are not produced that day for any definition. This is a stated design choice (the documents are the clocks' input), and the run names the failure.

**Today:**
- scripts/reattest.sh:276: `[ "$failed" -eq 0 ] || exit 1`.
- .github/workflows/rescan.yml:744 (status_previous needs reattest success), then :792, :868, :886, :897 and the page job :1043 chain from it.
- .specs/dhc-catalogue-mvp/design.md:305-306: "a failed re-attestation still withholds the status (its documents are the clocks' input)".
- **Related decided fix:** F3 (cluster 3.3) adds a new way for one digest to fail here: when the registry shows an OpenVEX attestation but none verifies, "the digest fails (error line, no --replace, the run red)". If that counts in reattest.sh's failed total, each such day withholds every definition's status. Not verified how F3 will be built.

**Who is affected:** The owner and page readers, for all definitions that day.

**Options:**
1. **Leave it.** The choice is deliberate and named; a status built on a missing document would be a guess.
2. **Withhold per digest.** The status is built for every definition, and a digest whose re-attestation failed is shown as "not re-attested today" with yesterday's clocks. Cost: three or more slices across reattest.sh, the status builder and the page. Risk: a new "partial status" state to get right; more than the finding is worth unless failures become frequent.

**Decision:** [ ] 1  [ ] 2   Notes:

## F72: The status issue body grows without limit

**In short:** The daily status issue keeps every fixed finding for ever, as a table row and in the JSON block at the end of the body. GitHub limits an issue body to 65,536 characters. Once the body passes that, the daily update fails every day (by name), and the stored record stops advancing.

**Today:**
- triage/rescan/status.go:489-505: findings from the previous status are carried forward; one absent today becomes "fixed" and stays.
- status.go:744-753: a row per fixed finding in a details block; :756-759: the whole status as JSON.
- .github/workflows/rescan.yml:875: `gh issue edit "$NUMBER" --body-file ...` under `set -euo pipefail`.
- The current body size of the status issue was not measured (it needs GitHub; no network here).

**Who is affected:** Latent: the owner, once the body is large.

**Options:**
1. **Leave it.** When it fails, it fails by name.
2. **Warn before the limit.** The status step warns when the body passes a set share of 65,536 characters (for example 80 percent), so the owner decides before it breaks. Cost: one test-first slice.
3. **Bound the growth.** Fixed findings older than a set age leave the issue body and live only in the uploaded status data (rescan.yml:884-887). Cost: two or three slices; the previous-status read must then come from the artifact, a larger change.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F73: The triage READMEs say the folders start empty

**In short:** triage/README.md and triage/accepted-risk/README.md say their folders "start empty". They hold 12 VEX documents and 16 exception entries, and a fork inherits them.

**Today:**
- triage/README.md:15-16: "It starts empty: nothing is excused until a triage decision is made."
- triage/accepted-risk/README.md:7-8: "Starts empty, and that is the correct default".
- `ls triage/vex`: 12 documents; triage/accepted-risk/grafana.yaml: 16 entries (counted here).

**Who is affected:** A fork, which may not expect inherited decisions about images it may not build.

**Options:**
1. **Docs only.** Both say "started empty; holds this catalogue's decisions; a fork removes the ones for images it does not build". Cost: two sentences.
2. **Leave it.** The sentences describe the principle.

**Decision:** [ ] 1  [ ] 2   Notes:

## F74: triage/README.md says the Trivy gate consumes triage/vex/

**In short:** triage/README.md says the folder of VEX documents is "consumed by the Trivy scan gate" and that Trivy reads it via `--vex`. Trivy never reads that folder: a script compiles it into per-digest documents first, and Trivy reads those. The README also leaves out the release and the rescan, which use it too. The README states the right model further down.

**Today:**
- triage/README.md:15, :119-121 ("consuming `triage/vex/` via `--vex`"), :172.
- .github/workflows/build.yml:531: "triage/vex/ is source and is never handed to a scanner"; :555 the gate compiles it; scripts/scan-image.sh:50 passes the compiled files.
- build.yml:988 and :1076 (release), rescan.yml:191-192 (rescan) compile it too.
- triage/README.md:298: "What you write here is source. A scanner never sees it."

**Who is affected:** A reader of the README.

**Options:**
1. **Docs only.** The three places say "compiled per digest by compile-vex.sh for the PR gate, the release and the rescan; Trivy reads the compiled document". Cost: three short edits.
2. **Leave it.** The re-check called it imprecise, not wrong about who uses the files.

**Decision:** [ ] 1  [ ] 2   Notes:

## F75: triage/README.md says scan and feed failures soft-fail; a KEV failure fails the run

**In short:** triage/README.md says scan and feed failures "soft-fail (skip and warn)". A failed KEV feed fails the run by name and withholds the issues and status; the enumeration hard-fails too. Scans and the EPSS lookup do soft-fail today, but decided fixes change both.

**Today:**
- triage/README.md:214-216: "Scan and feed failures soft-fail (skip + warn) so a transient outage never turns the cron permanently red".
- .github/workflows/rescan.yml:200-206: a failed scan is skipped and counted; :612-613: a failed EPSS lookup becomes empty data.
- rescan.yml:422-428 (KEV unavailable is `rc=1`), :607 and :800-801 (no issue set, no status without it); :135-140 the enumeration with `set -euo pipefail`.
- triage/README.md:67-70 states the KEV case correctly.
- **Decided fixes that change this sentence:** F9 (cluster 3.3): failed scans are skipped, counted and the run goes red at the end. F18 (cluster 3.6): the EPSS lookup retries; on failure issues are filed with "EPSS: unavailable" and the run warns. F9's disposition names the documents it corrects (design.md:1697, the manual :620, the workflow comment) but not triage/README.md:214-216.

**Who is affected:** A reader of the README.

**Options:**
1. **Docs only, in the clusters that change the behaviour.** When F9 and F18 land, triage/README.md:214-216 is rewritten to say: the enumeration and KEV fail the run; scans are skipped and counted, the run red at the end (F9); EPSS is marked unavailable and filled in later (F18). Cost: one paragraph, added to F9's documents list.
2. **Docs only, now.** Correct the KEV half today; edit again after F9 and F18. Cost: two edits.

**Decision:** [ ] 1  [ ] 2   Notes:

## F76: "One issue per CVE" is one issue per scanner id, and a closed issue can be filed again

**In short:** The documents say the rescan files "one issue per CVE". It files one per scanner id, which can be a CVE or a GHSA advisory id. The duplicate check reads only open issues (up to 500); on a day the lifecycle withholds reopens, a finding whose issue is closed gets a second, new issue.

**Today:**
- triage/README.md:195-197 and docs/user-manual.md:799: "one issue per (new) CVE".
- triage/rescan/report.go:131: findings grouped by `v.VulnerabilityID`.
- .github/workflows/rescan.yml:625-629: the marker carries the marker is "the scanner's vulnerability id", a CVE or "a GHSA advisory"; :630 `gh issue list --state open --label cve --limit 500`.
- rescan.yml:327-331: when some reports were not attested, closes and reopens are withheld that day.
- docs/lanes.md:864 says "one issue per new finding" (right).
- **Related decided fix:** F24 (cluster 3.3) makes this same read (:630) retry three times and fail by name; it does not change `--state open` or the limit.

**Who is affected:** A reader of the README; and the owner, who may see a duplicate issue after a day with withheld reopens.

**Options:**
1. **Docs only.** "One issue per scanner id (a CVE or GHSA id)". Cost: two sentences.
2. **Docs, and dedup against closed issues too.** The read at :630 lists open and closed `cve` issues, so a closed issue's finding is not refiled (the lifecycle reopens it on an attested day). Cost: one test-first slice, in cluster 3.3 beside F24's change to the same line. Risk: the list grows with closed issues, so the 500 limit needs raising or paging.
3. **Leave it.**

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F77: The documents say an expired exception reddens only the affected pull request; it reddens every one

**In short:** The documents say expiry is raised by the daily rescan because reddening whichever pull request runs that day "would blame the wrong change", and that only "the next affected PR goes red". In fact validate's lint fails every pull request from the day after expiry, whatever it touches. The behaviour is louder than the documents say, not quieter.

**Today:**
- triage/README.md:220-223, .github/workflows/rescan.yml:562-566 (comment), docs/user-manual.md:1057-1058.
- .github/workflows/validate.yml:3-4: `pull_request` with no paths filter; :79-80 runs lint-accepted-risk.sh.
- scripts/lint-accepted-risk.sh:180-183: a past `expired_at` is an `::error`; :188 exit 1.
- Seen live: docs/live-evidence.md:150 (validate run 40500526721 red at the lint); .specs/dhc-catalogue-mvp/tasks.md:454 ("validation fails every pull request on the past expiry").

**Who is affected:** The owner, reading a red validate on an unrelated pull request.

**Options:**
1. **Docs only.** The three places say: the rescan warns inside the 14-day window; from the day after expiry, validate fails every pull request at the exception lint until the entry is re-decided or removed, and the scan gate fails pull requests that build the image. Cost: three short edits.
2. **Make the code match the documents.** On a pull request that does not touch the exception file or the image, a past expiry is a warning, not an error. Cost: one or two slices. Risk: a lapsed acceptance can sit unnoticed longer, against the purpose of Req 6.11.

**Decision:** [ ] 1  [ ] 2   Notes:

## F78: "One implementation of expired" is at least four

**In short:** The documents say the daily expiry notice reuses the lint, so there is "one implementation of expired" and the notice can never disagree with the gate. In fact four things decide expiry: Trivy itself, the lint, the VEX compiler and the exception-tier check. Trivy stops honouring an entry at midnight UTC of its expiry day; the three scripts keep it live through that day. They disagreed for one day in the live drill. The difference costs mismatched notes, not coverage.

**Today:**
- triage/README.md:218-220, docs/lanes.md:849, .github/workflows/rescan.yml:568-569: "one implementation".
- scripts/lint-accepted-risk.sh:180-186 (`days < 0` is expired); scripts/compile-vex.sh:312-315 (`exp < today`); scripts/check-exceptions.sh:114 (`expiry < today`).
- triage/LOG.md:3473-3487: the drill's one-day difference, "recorded here as the documented one, not as a defect row"; docs/live-evidence.md:176.
- tasks/todo.md:115-124: an open item, "Either align the three scripts to Trivy's clock ... or document the expiry day as such ...; the owner's call".

**Who is affected:** The owner on the expiry day.

**Options:**
1. **Docs only, and close the open item that way.** The documents say: Trivy, the lint, the compiler and the tier check each read `expired_at`; Trivy's expiry day is the first day without coverage, the scripts' the last day with it; the gate and scan follow Trivy, the stricter. Cost: docs only; the todo item is closed by this choice.
2. **Align the three scripts to Trivy's clock.** One shared rule (the expiry date is the first day without coverage) used by the lint, the compiler and the tier check. Cost: two or three slices plus fixture dates. Risk: every existing `expired_at` effectively ends a day earlier; entries expiring that week need checking.

**Decision:** [ ] 1  [ ] 2   Notes:

## F79: The manual's scan-gate steps leave out the KEV exception-tier step

**In short:** The manual lists the steps of the pull request scan gate. It leaves out the step that checks each accepted-risk exception against its time limit, which depends on whether CISA lists the CVE as exploited (the KEV feed), and which fails the pull request when the KEV feed is down. It also writes the severity range as a fixed "HIGH,CRITICAL", where the policy file declares it.

**Today:**
- docs/user-manual.md:342-399: "build: the scan gate", steps 1 to 8; :380 "one Trivy run over `HIGH,CRITICAL`".
- .github/workflows/build.yml:877-894: the step "exception tiers against KEV (Req 6.50)", which fails closed when the feed is unavailable (:890-892).
- The manual names check-exceptions.sh only in the scripts table (docs/user-manual.md:1650); docs/lanes.md:355 and :383 draw the step.

**Who is affected:** A reader of the manual: that step can fail a pull request.

**Options:**
1. **Docs only.** A step for the exception tiers (with the fail-closed KEV fetch) goes into the list, and :380 says "over the policy file's decision aperture (HIGH and CRITICAL here)". Cost: one paragraph. Fits cluster 3.6 (F18, F19, F26: KEV and EPSS), which changes the KEV readers.
2. **Leave it.** lanes.md draws it.

**Decision:** [ ] 1  [ ] 2   Notes:

## F80: design.md says a drill run publishes attestations only

**In short:** The rescan can be run as a "drill" that swaps the KEV feed for a test one. The design says a drill run publishes attestations only, and the issues, status and page wait for the next scheduled run. With the `kev-synthetic` drill the issues, status and page all run; with `kev-outage` the issue set and status are withheld but issue closes and supply-chain issues still happen. The manual says this correctly.

**Today:**
- .specs/dhc-catalogue-mvp/design.md:1744: "A drill run is red by name and publishes attestations only: the issue set, the status and the page wait for the next scheduled run."
- .github/workflows/rescan.yml:415-423: the substituted feed is fetched like the real one; the enrich, report, status and page steps follow as on any run (:597 onward, :790 onward, :1040 onward).
- docs/user-manual.md:624-632: `kev-outage` publishes no issue set, status or page; `kev-synthetic` publishes them with that feed's KEV column.

**Who is affected:** A reader of the design.

**Options:**
1. **Docs only.** design.md:1744 says what the manual says, per drill. Cost: two sentences.
2. **Leave it.**

**Decision:** [ ] 1  [ ] 2   Notes:

## F81: The manual says a Pages dashboard does not exist yet

**In short:** One sentence in the manual says "A Pages dashboard, if one is ever wanted, is presentation over that JSON". The catalogue page exists and is deployed daily, and the same manual describes it.

**Today:**
- docs/user-manual.md:859-860: "A Pages dashboard, if one is ever wanted, is presentation over that JSON and nothing else."
- .github/workflows/rescan.yml:892-900 (the page artifact) and :1040 onward (the page job).
- docs/user-manual.md:917 onward: "The catalogue page".

**Who is affected:** A reader of the manual.

**Options:**
1. **Docs only.** "The catalogue page (below) is presentation over that JSON and nothing else", with a link. Cost: one sentence.
2. **Leave it.**

**Decision:** [ ] 1  [ ] 2   Notes:

## F82: yamllint skips three paths

**In short:** yamllint (a YAML style and syntax checker) runs on the whole repository but is told to skip `data/`, `temp/` and the chart template folders. The templates are Go templates, not YAML, and are checked by rendering. `data/` holds no YAML today, and `temp/` does not exist.

**Today:**
- .yamllint.yaml:17-20: `ignore:` data/, temp/, chart/*/templates/.
- .github/workflows/validate.yml:22-25: `yamllint .`.
- `git ls-files data`: no .yaml or .yml file; `temp/` does not exist in the worktree (and .gitignore:5 ignores it).

**Who is affected:** Nobody today; a future research input could merge malformed.

**Options:**
1. **Leave it.** Each skip has a reason (templates are not YAML; data/ is research input; temp/ is ignored by git).
2. **Lint data/ too.** Remove `data/` from the ignore list. Cost: one line; a future malformed research file then fails validate.
3. **Docs only.** Req 7.2's ledger row or the conventions name the three skips and why.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F83: A string permissions block crashes the workflow lint instead of naming the value

**In short:** A workflow can set `permissions: write-all` or `read-all` (a string) instead of a list of scopes. The workflow-policy lint assumes a list and crashes with a Python error, so the run is red but no line names the value. No workflow uses the string form today.

**Today:**
- scripts/lint-workflow-policy.sh:101-108: `diff_perms` calls `.get` on the value (`actual = actual or {}`, then `actual.get(k)`); :110 calls it on the workflow's `permissions`.
- docs/lanes.md:176: "Each fails naming the value, file or entry that differs."
- The review's probes (`AttributeError`, exit 1, no `::error` line) were not repeated here; the code above has no string case.

**Who is affected:** The owner: a red run with a traceback.

**Options:**
1. **Name the value.** A permissions value that is not a map fails with an `::error` naming the workflow and the value ("permissions must be a map of scopes; found 'write-all'"). Cost: one test-first slice. Risk: none.
2. **Leave it.** It is red either way; nobody writes the string form here.

**Decision:** [ ] 1  [ ] 2   Notes:

## F84: govulncheck's checksum is not recorded here

**In short:** Req 7.5 asks for every executable's checksum to be recorded in this repository. govulncheck is installed with `go install ...@v1.6.0`; its checksum control is Go's public checksum database (sumdb), not a file in the repository. The documents say so, and the step does not gate anything.

**Today:**
- .github/workflows/build.yml:778-782: "No *_SHA256 beside it ... the Go sumdb already gives every module version go.sum-style checksum verification"; `GOVULNCHECK_VERSION: v1.6.0`; :792 `go install`.
- docs/CONVENTIONS.md:85-86: "govulncheck is exact-pinned with the Go module sumdb as its checksum control".
- No go.sum for it is tracked: a grep finds `golang.org/x/vuln` in neither test/go.mod nor triage/rescan/go.mod.
- **Related decided fixes:** F30 (cluster 3.14) pins the Go toolchain through a `toolchain` line, "verified by the checksum database", the same kind of control; F36 (cluster 3.14) adds trust-table rows for CI tools "saying how each is pinned"; F21 (cluster 3.9) makes the install retry and fail by name.

**Who is affected:** Little: the step is non-gating.

**Options:**
1. **Narrow Req 7.5.** A checksum recorded here, or for Go modules and toolchains, the public checksum database named beside the pin. Docs only; F30's toolchain pin then falls under the same wording.
2. **Record it here.** A small tools module (go.mod and go.sum tracked) from which govulncheck is installed, so go.sum holds its checksum; Renovate's gomod manager keeps it. Cost: one slice. Risk: one more module to maintain.
3. **Leave it.** CONVENTIONS.md already states the control.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F85: A newer major of a pinned tool waits for dashboard approval

**In short:** Req 7.6 says every pinned tool's updater opens a pull request for a newer version. Req 3.4 says a new major version waits for approval on Renovate's Dependency Dashboard instead. The Renovate rule applies 3.4 to every dependency, tools included, so the two requirements conflict as written. cosign v3 is the live case.

**Today:**
- renovate.json5:336-341: `matchUpdateTypes: ["major"]`, `dependencyDashboardApproval: true`, no scope.
- scripts/install-tool.sh:85-92: cosign stays on v2; "v3 changes the bundle and stays behind the major gate".

**Who is affected:** The owner: two requirements that cannot both be met.

**Options:**
1. **Narrow Req 7.6.** "... opens a pull request for a newer version, a new major behind dashboard approval (Req 3.4)". Docs only.
2. **Exempt tools from the major gate.** The rule gets a scope so tool pins open major pull requests directly. Cost: one slice with a managers.test.mjs fixture. Risk: cosign v3 and similar majors arrive as pull requests that must be closed by hand until the tool is ready.
3. **Leave it.** The comment at renovate.json5:337 explains it.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F86: Two dispatch inputs have no allowed values, and drill substitutes are checked only at dispatch

**In short:** Req 7.7 says each manual-run ("dispatch") input is declared with its allowed values, and a drill's substitutes beside it. Two inputs, `image` (build) and `component` (e2e), are free text; they are checked at run time against the active set. The drill substitutes live in another section of the policy file, and nothing in validate checks that each drill option has a substitute; a missing one is refused only when someone dispatches it.

**Today:**
- catalogue-policy.yaml:254-256 and :306-308: `type: string`; .github/workflows/build.yml:36-40 and e2e.yml:19-23 the same.
- build.yml:89-94: a dispatched name not in the active set fails by name.
- catalogue-policy.yaml:269-272: the `drill` input, `options: [none, kev-outage, kev-synthetic]`, comment "the substitutes are triage.drills above"; :197-199 `triage.drills`.
- scripts/triage-policy.sh:87-99: the only binding, at dispatch (:95-96 refuses an undeclared drill).

**Who is affected:** Wording mostly: the values are declared and held at run time.

**Options:**
1. **Narrow Req 7.7, and check the drill pairs.** Req 7.7 admits a free-text input refused at run time against a declared list (the active set); validate gains a check that every drill option other than `none` has a `triage.drills` entry and the reverse. Cost: docs plus one test-first slice.
2. **Narrow Req 7.7 only.** Docs only; a missing substitute stays a dispatch-time refusal.
3. **Make the two inputs choices.** `options:` listing the active definitions and components. Cost: the workflow files must change with every activation, and the lint keeps them equal; more churn than the finding is worth.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F87: CONVENTIONS.md says the frontend compiles every definition on each PR build

**In short:** CONVENTIONS.md says the DHI frontend, the authoritative check of a definition, "compiles every definition on each PR build". A pull request builds only the definitions it changes (plus a few added for VEX, exception and gate changes); one that touches no definition compiles none.

**Today:**
- docs/CONVENTIONS.md:180-182: "it compiles every definition on each PR build".
- .github/workflows/build.yml:103-106: on a pull request, names come from changed `image/*/image.yaml`; :107 onward VEX and exception files add their images; :140-145 a change to build.yml adds one canary; :161-165 inactive ones drop out.
- docs/lanes.md:257 and :334 say it correctly.

**Who is affected:** A reader of the conventions.

**Options:**
1. **Docs only.** "it compiles each changed definition on the pull request that changes it". Cost: one sentence. Can ride with F28's CONVENTIONS.md pass (cluster 3.15).
2. **Leave it.**

**Decision:** [ ] 1  [ ] 2   Notes:

## F88: The manual's line for the workflow-policy lint leaves out dispatch inputs

**In short:** The manual's scripts table says the workflow-policy lint holds "every workflow's cron and permissions" to the policy file. Since 2026-10-23 it also holds every manual-run input. The validate step's name says the same short thing.

**Today:**
- docs/user-manual.md:1672: "Every workflow's cron and permissions equal the policy file's declarations, both directions (Req 7.10)".
- .github/workflows/validate.yml:92: step name "workflow schedule + permissions vs policy file (Req 7.10)".
- scripts/lint-workflow-policy.sh:15-20 (header) and :76-99: dispatch inputs are held too.

**Who is affected:** A reader of the manual.

**Options:**
1. **Docs only.** The table row says "cron, permissions and dispatch inputs". Cost: one cell.
2. **Docs and the step name.** As 1, and validate.yml:92's step name gains "+ dispatch inputs". Cost: one more line. Risk: none; the job name, not the step name, is the required check (main_sec.json:45).
3. **Leave it.**

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F89: A LOG citation can resolve to a heading inside a code block

**In short:** Exceptions and VEX statements cite a heading in triage/LOG.md, and a lint checks that the heading exists. The lint takes every line starting with `#` as a heading, including lines inside a fenced code block, which GitHub does not render as headings. A citation to such a line would pass with no anchor behind it. LOG.md has no such line today.

**Today:**
- scripts/lint-log-anchors.sh:47-55: every line matching `^(#{1,6})\s+` becomes a heading; no fence tracking.
- A scan of triage/LOG.md for `#` lines inside ```-fences finds none.
- The review's probe was not repeated here.
- **Related decided fixes:** F22 (cluster 3.9) makes this lint read each cited LOG section for an evidence kind; F31 (cluster 3.16) makes the ledger lint use "the lint-log-anchors.sh resolver" for about 97 new LOG citations. Both widen what rests on this resolver; neither fixes the fence case.

**Who is affected:** Latent.

**Options:**
1. **Track fences in the resolver.** Lines inside ``` or ~~~ fences are not headings. Cost: one test-first slice. It would fit cluster 3.9 or 3.16, before F22 and F31 rely on the resolver more.
2. **Leave it.** No fenced heading-like line exists.

**Decision:** [ ] 1  [ ] 2   Notes:

## F90: The documents say the smoke test runs the recipe verbatim and reports every step's exit code

**In short:** The daily smoke test runs the README's verify recipe against one published image. The documents say it runs the recipe "verbatim" and reports "every step's exit code". In fact it splits the recipe into steps, puts the real digest in place of `REF`, runs each step in its own shell with `pipefail` added, and records only "ok" or "failed"; the exit code appears only in a failed step's error line.

**Today:**
- scripts/consumer-smoke.sh:72-83: the recipe split into steps; :76-78 `REF=` replaced; :98 `bash -o pipefail -c` per step; :99 and :184 only ok or failed; :102 the exit code in the error line only.
- The claim: docs/user-manual.md:313, :553-555, :880, :1688; docs/CONVENTIONS.md:448; docs/live-evidence.md:230; Req 9.13 (.specs/dhc-catalogue-mvp/requirements.md:257, "verbatim").
- docs/lanes.md:1143 states the truth ("not word for word").
- **Related decided fix:** F11 (cluster 3.2): the rendered recipe opens with `set -euo pipefail` and consumer-smoke.sh drops its own `-o pipefail`, "so the daily test runs the recipe as published". After F11 the pipefail part of this finding is gone; the splitting and the REF substitution stay.

**Who is affected:** A reader of the manual.

**Options:**
1. **Docs only, in cluster 3.2.** The places above say: the recipe's commands are run one step per shell against one supported digest (REF set to it), and the report gives each step's result, with the exit code of a failed step. Req 9.13's "verbatim" is read as "the published commands, unchanged". Cost: docs only, in the pull request that changes the smoke test anyway.
2. **Docs, plus record every exit code.** As 1, and the report records each step's exit code, not only ok or failed. Cost: one small slice.
3. **Run the recipe as one script.** No splitting: the whole recipe, with REF set, in one shell. Cost: one or two slices. Risk: the report loses per-step results, the thing the summary is built on.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F91: SECURITY.md says no digest has been revoked and no advisory published

**In short:** SECURITY.md says "No digest has been revoked" and that no advisory "has been published as of 2026-09-07". The revocation drill (task 16.12) revoked the drill image's digest on 2026-11-05, and its advisory was published on 2026-11-07. The advisory sentence is dated, so it was true for its date, but a reader takes it as current.

**Today:**
- SECURITY.md:191: "None has been published as of 2026-09-07."; :203: "No digest has been revoked."
- triage/revocations.yaml:24-30: drill-app `sha256:cf147012...`, `withdrawal: delete-version`, advisory GHSA-mxcv-w9jx-vj6j, date 2026-11-05.
- docs/live-evidence.md:221 (the advisory published 2026-11-07), :222, :224.
- **Related decided fix:** F37 (cluster 3.2) rewrites SECURITY.md's SLSA claim; it does not touch these two sentences.

**Who is affected:** A consumer reading the trust statement.

**Options:**
1. **Docs only, in cluster 3.2.** :203 says one digest has been revoked, in a drill (with the record link), and :191 names the one advisory published (2026-11-07, a drill) or drops the date line and points to the advisories page. Cost: two sentences, in the pull request that already edits SECURITY.md.
2. **Docs only, in the documents cluster (3.17).**
3. **Leave it.**

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F92: The terms memo's re-verification date has passed

**In short:** SECURITY.md's statement on the DHI redistribution terms rests on a memo whose sources were to be "re-verified by 2026-11-21". That date has passed with no new memo, and the register row and the todo item still show it open. This is a time-bound item in the review.

**Today:**
- SECURITY.md:251-252: "Its sources are re-verified by 2026-11-21."
- docs/CONVENTIONS.md:478: register row M6, due 2026-11-21.
- tasks/todo.md:219: "2026-11-21: register row M6, re-verify the DHI terms memo." still listed.
- `ls data`: one terms memo, data/dhi-terms-2026-08-21.md.
- SECURITY.md's last change, af56ccf (2026-11-22), did not touch the date.
- The review's "Time-bound items", item 2. F35's disposition says "M6's passed review-by stays with F92".

**Who is affected:** A consumer relying on the terms statement.

**Options:**
1. **Re-verify (owner action).** The owner re-reads the memo's sources on the host (open-web research, per the repository's CLAUDE.md), drops a dated memo in data/, and the statement, M6 and the todo item get the new date. Cost: the owner's research time plus a docs pull request.
2. **Re-decide the date without re-verifying.** A new date with a recorded reason (for example "no Docker change seen"), the compat pattern. Cost: docs only. Risk: the statement rests on a three-month-old reading.
3. **Add a register-date check.** A lint fails validate when a register row's date has passed, like the compat date (Req 4.8). Cost: one or two slices; it would have caught this, and it changes nothing about the memo itself, so it comes on top of 1 or 2.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F93: Decision 10 says the daily checks are all anonymous

**In short:** Decision 10 says the new daily checks are "all anonymous reads or pulls, no new permissions", so they see what a consumer sees. The rescan job logs in to ghcr.io at the start and never logs out, so the smoke test, the portability scans and the revoked-tags listing run with the workflow's login. Only the governance and visibility checks read anonymously. That images can be pulled anonymously is asserted separately (Req 2.21).

**Today:**
- .specs/dhc-catalogue-mvp/design.md:650-652: "four assertions (reporting enabled, ruleset drift, revoked tags, consumer smoke), all anonymous reads or pulls".
- .github/workflows/rescan.yml:106-111: `docker/login-action` to ghcr.io with the workflow token; no logout step (a grep finds no `logout` in rescan.yml).
- scripts/enumerate-catalogue.sh:71: `crane ls`, under that login.
- scripts/check-governance.sh:11: "Every read is anonymous, no token"; :70-75 a plain urllib request.
- docs/lanes.md:1116 already says the job is logged in, "so its pulls and reads are not anonymous".
- **Related:** kept-for-later.md I1 gives as its reason not to list the registry namespace now: "the daily checks are anonymous by design (Decision 10)". That reason rests on this sentence.

**Who is affected:** A reader of the design; and the owner's reasoning in I1.

**Options:**
1. **Docs only.** Decision 10 says which checks read anonymously (governance, visibility) and which run under the workflow's read login (smoke test, portability, revoked tags), and that anonymous pullability is asserted by 2.21. I1's reason is re-read in that light. Cost: one paragraph.
2. **Make the consumer-facing reads anonymous.** The smoke test and the revoked-tags listing run with an empty Docker config, so they see exactly what a consumer sees. Cost: two slices. Risk: rate limits on anonymous pulls; none measured.
3. **Leave it.** lanes.md already tells the truth.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes:

## F94: The revocation schema does not require the tombstone digest

**In short:** A revoked digest can be withdrawn by deleting the version or by parking its tags on a "tombstone" (a placeholder image). The documents say a tombstone withdrawal records the tombstone's digest. The schema makes that field optional whatever the withdrawal kind, so an entry with `withdrawal: tombstone` and no digest passes. The tombstone move is not built yet, so no entry is exposed.

**Today:**
- triage/revocations.schema.yaml:13-21: `withdrawn` with `withdrawal: enum('delete-version', 'tombstone')` and :19 `tombstone: regex(..., required=False)`.
- triage/revocations.yaml:11-13 and docs/user-manual.md:1111-1121: a tombstone withdrawal names the manifest; :1115-1121 "Not built".
- The one entry (triage/revocations.yaml:24-30) is `delete-version`.
- The review's probe was not repeated here.

**Who is affected:** Latent.

**Options:**
1. **Split the schema.** Two includes, `withdrawn-delete` (no tombstone) and `withdrawn-tombstone` (tombstone required), the same shape as the `replaced`/`withdrawn` split at :4. Cost: one small slice with a fixture each way.
2. **Leave it until B2 is built.** The first tombstone definition (user-manual.md:1119-1121) is the natural moment to tighten the schema.

**Decision:** [ ] 1  [ ] 2   Notes:
