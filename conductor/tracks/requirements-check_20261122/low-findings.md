# The low findings, F39 to F94: decision sheet

**What this is.** The 56 low findings of [review.md](./review.md) (F39 to F94), each put as a decision: what it is, what the code does today, who is affected, and two to four options with cost and risk. F1 to F38 are decided in review.md; where one of those decisions (or a phase 3 cluster in [plan.md](./plan.md)) already covers or changes a low finding, the entry says so, and "covered by F<n>'s fix" is an option where that is true.

## Status on 2026-12-24: closed

**All 56 are fixed.** 26 already carried a status line saying so. The other 30 still read "still open" or "partly fixed", so four read-only reader agents read each of them against main cb8c83bb on 2026-12-24; their outputs are kept unedited in `readings/lows-2026-12-24/` ([readings/README.md](./readings/README.md)). 28 of the 30 were fixed in every part the owner had decided. Two lacked a part: F76 one box of a diagram, F81 a sentence a later pull request had dropped. The track's closing pull request adds both, and corrects the same false statements where the readers found them in places no decision had named.

The sections below are the record of the earlier readings.

## Status on 2026-12-18

**What changed.** Batch 3 is complete. F64, F66 and F68 are fixed by #536 (pull request A, merged 2026-12-16, 0806c42), and F65 by #536 and #545 (pull request B, merged 2026-12-17, 4dc4801, the owner's answers of 2026-12-16, with #544 widening Req 7.10); F67 by its own track, `go-function-presence_20261210`; F73, F74 and F77 by the documents pull request of batch 3, #512 (merged 2026-12-10, 636facb), whose text is still on main. The 28 findings of batches 4 to 7 were read again on 2026-12-18 against main b68ecea3 by four read-only reader agents, one per batch; their outputs are kept unedited in `readings/lows-2026-12-18/` ([readings/README.md](./readings/README.md)): batch4.md to batch7.md, the 46 commits since f127ebf in commits-since-f127ebf.txt and the checksums in SHA256SUMS. One of the 28 was fixed on the way: #529 rewrote the CONVENTIONS.md sentence of F41. F43 and F82 are wider than on 2026-12-08. Batch 4 was decided by the owner the same day. Batch 4's documents merged as #565 on 2026-12-18 (78aa535), and batch 5 was decided by the owner the same day. Batch 5's documents merged as #568 on 2026-12-19 (b6105af), and batch 6 was decided by the owner on 2026-12-21. Batch 6's documents merged as #575 the same day (cee816a), and its code is built in #577. Each finding of batches 4 to 7 carries a status line of 2026-12-18 above the one of 2026-12-08, and F73, F74 and F77 one above their line of 2026-12-10.

**Counts of the 28**, by what main b68ecea3 does.
- Fixed: 1 (F41).
- Partly fixed: 3 (F44, F54, F88).
- Still open: 24 (F39, F40, F42, F43, F45, F47, F48, F49, F50, F51, F55, F56, F57, F59, F61, F62, F63, F79, F82, F83, F85, F86, F87, F89); F43 and F82 are wider.
- Decided on 2026-12-18, and counted above by what the code does today: the six of batch 4 (F43, F49, F54, F55, F79, F88) and the six of batch 5 (F42, F50, F51, F59, F63, F87).
- Decided on 2026-12-21, and counted above the same way: the seven of batch 6 (F45, F47, F48, F57, F62, F85, F86). Since then 1 is done by #575 (F85) and 6 are built in #577 (F45, F47, F48, F57, F62, F86); F57's last part, the e2e's own flag, goes in #578 (slice 79).
- Decided on 2026-12-24, and counted above the same way: the eight of batch 7 (F39, F40, F44, F56, F61, F82, F83, F89), each run again or read against main 64aaa4b0 that day. F82 is done by #588, the documents pull request; the other seven are built in #590.

## Status on 2026-12-10

**What changed.** Batches 1 and 2 are decided and built (#474 to #487). The 36 findings of batches 3 to 7 were read again on 2026-12-08 against main f127ebf by five read-only reader agents, one per batch; their outputs are kept unedited in `readings/lows-2026-12-08/` ([readings/README.md](./readings/README.md)). None was fixed or moot then. Batch 3 was measured again by hand on 2026-12-10, against 183a90f and c8c1290 (the notes beside the readings), and decided by the owner that day; F67 went to a track of its own, `go-function-presence_20261210` (#511). Since f127ebf, main took #500, #505, #506 and #507: #500 rewrote the manual's row for the workflow-policy lint, which names dispatch inputs now, so F88 is partly fixed; F83 reproduces on c8c1290. Each finding below carries a status line of 2026-12-08 (2026-12-10 for batch 3) above the one of 2026-12-03.

**Counts of the 36.**
- Decided: 8 (batch 3: F64, F65, F66, F67, F68, F73, F74, F77).
- Partly fixed: 3 (F44, F54, F88).
- Still open: 25 (F39, F40, F41, F42, F43, F45, F47, F48, F49, F50, F51, F55, F56, F57, F59, F61, F62, F63, F79, F82, F83, F85, F86, F87, F89).

## Status on 2026-12-03, and the batches

**What changed.** The sheet below was written at b233a53 (2026-11-29). Main is now 7c6024e, after the fix pull requests #452 to #471. On 2026-12-03 every finding was read again against the code and documents of 7c6024e, each `file:line` checked, and each finding got a dated status line under its heading. For the open and partly fixed ones the "Today" list was rewritten with today's lines; for the fixed ones it is kept as the record, marked "before the fix". The options were not changed, so some still name a cluster or a decided fix that has since merged; the status line says what that merge did. Nothing is decided here.

**Counts.**
- Fixed: 4 (F46, F75, F78, F84).
- Partly fixed: 6 (F44, F54, F66, F70, F76, F90).
- Still open: 46 (F39, F40, F41, F42, F43, F45, F47, F48, F49, F50, F51, F52, F53, F55, F56, F57, F58, F59, F60, F61, F62, F63, F64, F65, F67, F68, F69, F71, F72, F73, F74, F77, F79, F80, F81, F82, F83, F85, F86, F87, F88, F89, F91, F92, F93, F94).
- No longer applies: none.

**The batches.** The 52 open and partly fixed findings, in seven batches of six to eight by theme, ordered so that the ones that could mislead a consumer or the owner come first (inside a batch too). A batch is a unit to decide together, not a decision.

### Batch 1. Governance and security documents a consumer reads

SECURITY.md, the manual and the design promise things to a consumer that are false or out of date: no digest revoked, which provenance is the verifiable link, which recipe runs daily, verbatim, anonymous, private, the terms memo date, the tombstone field.

| Finding | Title | Status 2026-12-03 |
|---|---|---|
| F91 | SECURITY.md says no digest has been revoked and no advisory published | open |
| F60 | The hardened-app README says the image is private | open |
| F52 | The manual's artifact list calls BuildKit provenance the verifiable link and leaves out the SLSA statement | open |
| F90 | The documents say the smoke test runs the recipe verbatim and reports every step's exit code | partly fixed (#453) |
| F53 | Decision 10 says the manual's recipe runs daily; the README's copy is what runs | open |
| F93 | Decision 10 says the daily checks are all anonymous | open |
| F92 | The terms memo's re-verification date has passed | open |
| F94 | The revocation schema does not require the tombstone digest | open |

### Batch 2. Rescan, status issue and page

What the daily run shows the owner and a consumer: what "attested" means on the page, a whole day withheld for one digest, the issue body size, a closed issue filed again, the lapse report skipped, and two documents about the page and the drill.

| Finding | Title | Status 2026-12-03 |
|---|---|---|
| F69 | "Attested" on the page means today's document was compiled, and a skipped digest shows "not attested" though it is | open |
| F71 | One failed re-attestation withholds the whole day's status, issue and page | open |
| F70 | The "scanned without its VEX" safeguard can never trigger | partly fixed (#456) |
| F76 | "One issue per CVE" is one issue per scanner id, and a closed issue can be filed again | partly fixed (#457) |
| F72 | The status issue body grows without limit | open |
| F58 | Two cases skip the daily compat-lapse report | open |
| F81 | The manual says a Pages dashboard does not exist yet | open |
| F80 | design.md says a drill run publishes attestations only | open |

**Decided 2026-12-05** by the owner, each entry below says how; the plan is in [spec.md](./spec.md), "Plan 2.4, batch 2".

### Batch 3. Triage and exceptions

The triage evidence and exceptions the owner decides on: the expiry claim that reddens every pull request, the LOG citation and its evidence, the module-level rule, ignore files elsewhere, dead exceptions, the README claims, and no fix-to-pull-request link.

| Finding | Title | Status 2026-12-03 |
|---|---|---|
| F77 | The documents say an expired exception reddens only the affected pull request; it reddens every one | open |
| F66 | The LOG citation is checked for existence, not for its evidence | partly fixed (#463) |
| F67 | "Never cite a module-level result" is not enforced | open |
| F74 | triage/README.md says the Trivy gate consumes triage/vex/ | open |
| F73 | The triage READMEs say the folders start empty | open |
| F65 | Only files named .trivyignore* count as Trivy ignore files, and temp/ and node_modules/ are skipped at any depth | open |
| F68 | A dead exception is not reported when a live sibling shares its id and statement | open |
| F64 | Nothing links a fix decision to a pull request | open |

**Decided 2026-12-10** by the owner, each entry below says how; the plan is in [spec.md](./spec.md), "Plan 2.4, batch 3". F67 is carried out by a track of its own, `go-function-presence_20261210` (#511), whose pull request records its decision.

### Batch 4. Manual and lanes statements that are false

The operator manual and lanes.md say something the code does not do: Renovate managers, a refused refresh, the scan-gate steps, the cron table, the validate list, the workflow-policy line.

| Finding | Title | Status 2026-12-03 |
|---|---|---|
| F54 | The documents say every built-in Renovate manager is off; two are on | partly fixed (#469) |
| F55 | lanes.md draws a refused refresh as a dead end; Renovate still opens the pull request | open |
| F79 | The manual's scan-gate steps leave out the KEV exception-tier step | open |
| F49 | The manual's cron table names one publish reason of several | open |
| F43 | The manual's list of validate checks is incomplete and out of order | open |
| F88 | The manual's line for the workflow-policy lint leaves out dispatch inputs | open |

**Decided 2026-12-18** by the owner, each entry below says how; the plan is in [spec.md](./spec.md), "Plan 2.4, batch 4".

### Batch 5. Design and CONVENTIONS statements that are false

design.md and CONVENTIONS.md: the drill none proof, the builder contract, Decision 6 (--recursive, yq), what compiles on a PR, the kyverno binary, who creates the kind cluster.

| Finding | Title | Status 2026-12-03 |
|---|---|---|
| F41 | CONVENTIONS.md still says the drill definition declares a none proof | open |
| F42 | The builder contract says nothing downstream reads a definition; several steps do | open |
| F50 | Decision 6 says attestations use --recursive, and cites retired criteria | open |
| F51 | Decision 6 still says workflows read the switches with yq | open |
| F87 | CONVENTIONS.md says the frontend compiles every definition on each PR build | open |
| F59 | CONVENTIONS.md says there is no kyverno binary in the devcontainer | open |
| F63 | design.md says e2e-framework creates the kind cluster; in CI the workflow does | open |

**Decided 2026-12-18** by the owner: F42, F50, F51, F59, F63 and F87, each entry below says how; the plan is in [spec.md](./spec.md), "Plan 2.4, batch 5". F41 needed no decision: #529 fixed it on 2026-12-15, before the re-reading.

### Batch 6. Workflow and release

Release and workflow behaviour: a malformed switch that stays green, the release-step lint and continue-on-error, the publish reasons without a diff, test/go.mod without e2e, the cert-manager CRD flag, the major-update gate, dispatch inputs.

| Finding | Title | Status 2026-12-03 |
|---|---|---|
| F47 | The rescan's switch step cannot fail on a malformed switch | open |
| F48 | The release-step lint does not see continue-on-error | open |
| F45 | Two publish reasons publish without showing what changed in the package set | open |
| F62 | A pull request changing only test/go.mod runs no e2e test, though the documents say a harness change smoke-tests | open |
| F57 | cert-manager's CRD install flag is a deviation the README does not list | open |
| F85 | A newer major of a pinned tool waits for dashboard approval | open |
| F86 | Two dispatch inputs have no allowed values, and drill substitutes are checked only at dispatch | open |

**Decided 2026-12-21** by the owner, each entry below says how; the plan is in [spec.md](./spec.md), "Plan 2.4, batch 6". Req 2.16, 7.6, 7.7 and 7.10 are reworded, documents first; F85 is documents only, the other six need the code pull request, and F57 a small follow-up pull request after it.

### Batch 7. Lint gaps

Lints that miss a case or report it badly: validate stops at the first red step, the LOG resolver reads fenced headings, the tag count and order, the frontend name, the README half of compat, the none-proof line, a string permissions block, yamllint ignores.

| Finding | Title | Status 2026-12-03 |
|---|---|---|
| F39 | A failing validate step hides the lints after it | open |
| F89 | A LOG citation can resolve to a heading inside a code block | open |
| F44 | Only the version part of a tag is checked | partly fixed (#469) |
| F40 | The lint does not check which build frontend a definition names | open |
| F56 | The README half of the compat decision is unchecked | open |
| F61 | The none-proof report is not printed on every validation run | open |
| F83 | A string permissions block crashes the workflow lint instead of naming the value | open |
| F82 | yamllint skips three paths | open |

**Decided 2026-12-24** by the owner, each entry below says how; the plan is in [spec.md](./spec.md), "Plan 2.4, batch 7". Req 1.6, 4.5, 5.9, 5.10, 7.2 and 9.18 are reworded and 7.17 is added, documents first; F82 is documents only, the other seven need the code pull request.

### Fixed since 2026-11-29 (the boxes stay, for the record)

| Finding | Title | Fixed by |
|---|---|---|
| F46 | The tag step moves every tag before it checks any | #471 |
| F75 | triage/README.md says scan and feed failures soft-fail; a KEV failure fails the run | #454 and #457 |
| F78 | "One implementation of expired" is at least four | #456 |
| F84 | govulncheck's checksum is not recorded here | #468 |

## The sheet as written on 2026-11-29

**How it was checked.** Every `file:line` below was opened in this worktree on 2026-11-29 (branch at b233a53). Since the review's commit (b8f1844) only a few files outside this track changed, all in place or by appending (chart/valkey/chart.yaml and README.md, docs/CONVENTIONS.md, docs/live-evidence.md, tasks/todo.md, triage/LOG.md), so the review's line numbers still hold elsewhere. Where the code no longer says what the finding says, the entry has a line "Changed since the review". The review's probes on scratch copies were not repeated; where an entry rests on one, it says so.

**How to decide.** Tick one box per finding (`[x] 2`) and add a note if you like. The findings are in number order below; the table groups the ones that would naturally be decided together. A decision says what to do, not when: the cluster names are only where the work would fit.

**Where the suggestions are.** In [low-findings-suggestions.md](./low-findings-suggestions.md), one per finding, kept apart so you can decide first and compare after. Nothing in this file is a recommendation.

**Changed since the review:** F39 (the valkey date that made validate fail on every pull request was re-decided to 2026-12-24) and F56 (the valkey README's decision section is now longer). F55 has new live evidence from F12's debug run.

## The 56 findings, grouped

| Group | Finding | Title | Decided fix it touches | Status 2026-12-03 |
|---|---|---|---|---|
| Validate runs and their reports | F39 | A failing validate step hides the lints after it | none | open |
| Validate runs and their reports | F61 | The none-proof report is not printed on every validation run | F39 (this sheet) | open |
| Validate runs and their reports | F58 | Two cases skip the daily compat-lapse report | none | open |
| Definition and tag lints | F40 | The lint does not check which build frontend a definition names | F5, cluster 3.12 (does not cover) | open |
| Definition and tag lints | F44 | Only the version part of a tag is checked | F28, cluster 3.15 (covers) | partly fixed (#469) |
| Definition and tag lints | F56 | The README half of the compat decision is unchecked | F28, cluster 3.15 (the marking) | open |
| Release path | F45 | Two publish reasons publish without showing what changed in the package set | none | open |
| Release path | F46 | The tag step moves every tag before it checks any | none | fixed (#471) |
| Release path | F47 | The rescan's switch step cannot fail on a malformed switch | none | open |
| Release path | F48 | The release-step lint does not see continue-on-error | none | open |
| Daily rescan: issues, status and page | F69 | "Attested" on the page means today's document was compiled, and a skipped digest shows "not attested" though it is | none | open |
| Daily rescan: issues, status and page | F70 | The "scanned without its VEX" safeguard can never trigger | F9, cluster 3.3 | partly fixed (#456) |
| Daily rescan: issues, status and page | F71 | One failed re-attestation withholds the whole day's status, issue and page | F3, cluster 3.3 | open |
| Daily rescan: issues, status and page | F72 | The status issue body grows without limit | none | open |
| Daily rescan: issues, status and page | F76 | "One issue per CVE" is one issue per scanner id, and a closed issue can be filed again | F24, cluster 3.3 | partly fixed (#457) |
| VEX evidence and LOG citations (next to F22) | F66 | The LOG citation is checked for existence, not for its evidence | F22, cluster 3.9 (covers part) | partly fixed (#463) |
| VEX evidence and LOG citations (next to F22) | F67 | "Never cite a module-level result" is not enforced | F22, cluster 3.9 (covers) | open |
| VEX evidence and LOG citations (next to F22) | F89 | A LOG citation can resolve to a heading inside a code block | F22 (3.9), F31 (3.16) | open |
| Exceptions and expiry | F65 | Only files named .trivyignore* count as Trivy ignore files, and temp/ and node_modules/ are skipped at any depth | none | open |
| Exceptions and expiry | F68 | A dead exception is not reported when a live sibling shares its id and statement | none | open |
| Exceptions and expiry | F77 | The documents say an expired exception reddens only the affected pull request; it reddens every one | none | open |
| Exceptions and expiry | F78 | "One implementation of expired" is at least four | open item in tasks/todo.md | fixed (#456) |
| Renovate | F54 | The documents say every built-in Renovate manager is off; two are on | cluster 3.13 | partly fixed (#469) |
| Renovate | F55 | lanes.md draws a refused refresh as a dead end; Renovate still opens the pull request | F12, cluster 3.13 (measured it) | open |
| Renovate | F85 | A newer major of a pinned tool waits for dashboard approval | F13, cluster 3.13 | open |
| Verification and provenance text (next to F11, F37) | F52 | The manual's artifact list calls BuildKit provenance the verifiable link and leaves out the SLSA statement | F37, cluster 3.2 | open |
| Verification and provenance text (next to F11, F37) | F53 | Decision 10 says the manual's recipe runs daily; the README's copy is what runs | F11, cluster 3.2 | open |
| Verification and provenance text (next to F11, F37) | F90 | The documents say the smoke test runs the recipe verbatim and reports every step's exit code | F11, cluster 3.2 (removes the pipefail half) | partly fixed (#453) |
| Verification and provenance text (next to F11, F37) | F91 | SECURITY.md says no digest has been revoked and no advisory published | F37, cluster 3.2 (same file) | open |
| Charts and e2e | F57 | cert-manager's CRD install flag is a deviation the README does not list | F28, cluster 3.15 (does not cover) | open |
| Charts and e2e | F62 | A pull request changing only test/go.mod runs no e2e test, though the documents say a harness change smoke-tests | F2, cluster 3.5 | open |
| Charts and e2e | F63 | design.md says e2e-framework creates the kind cluster; in CI the workflow does | none | open |
| Workflow-policy lint and dispatch inputs | F83 | A string permissions block crashes the workflow lint instead of naming the value | none | open |
| Workflow-policy lint and dispatch inputs | F86 | Two dispatch inputs have no allowed values, and drill substitutes are checked only at dispatch | none | open |
| Workflow-policy lint and dispatch inputs | F88 | The manual's line for the workflow-policy lint leaves out dispatch inputs | none | open |
| Pins and checksums | F84 | govulncheck's checksum is not recorded here | F30, F36 (3.14), F21 (3.9) | fixed (#468) |
| Owner action, time-bound | F92 | The terms memo's re-verification date has passed | F35, cluster 3.17 | open |
| Revocation schema | F94 | The revocation schema does not require the tombstone digest | none | open |
| Small document corrections | F41 | CONVENTIONS.md still says the drill definition declares a none proof | F28, cluster 3.15 (same file) | open |
| Small document corrections | F42 | The builder contract says nothing downstream reads a definition; several steps do | none | open |
| Small document corrections | F43 | The manual's list of validate checks is incomplete and out of order | none | open |
| Small document corrections | F49 | The manual's cron table names one publish reason of several | none | open |
| Small document corrections | F50 | Decision 6 says attestations use --recursive, and cites retired criteria | none | open |
| Small document corrections | F51 | Decision 6 still says workflows read the switches with yq | none | open |
| Small document corrections | F59 | CONVENTIONS.md says there is no kyverno binary in the devcontainer | none | open |
| Small document corrections | F60 | The hardened-app README says the image is private | none | open |
| Small document corrections | F64 | Nothing links a fix decision to a pull request | none | open |
| Small document corrections | F73 | The triage READMEs say the folders start empty | none | open |
| Small document corrections | F74 | triage/README.md says the Trivy gate consumes triage/vex/ | none | open |
| Small document corrections | F75 | triage/README.md says scan and feed failures soft-fail; a KEV failure fails the run | F9 (3.3), F18 (3.6) | fixed (#454 and #457) |
| Small document corrections | F79 | The manual's scan-gate steps leave out the KEV exception-tier step | F26, cluster 3.6 | open |
| Small document corrections | F80 | design.md says a drill run publishes attestations only | none | open |
| Small document corrections | F81 | The manual says a Pages dashboard does not exist yet | none | open |
| Small document corrections | F82 | yamllint skips three paths | none | open |
| Small document corrections | F87 | CONVENTIONS.md says the frontend compiles every definition on each PR build | F28, cluster 3.15 (same file) | open |
| Small document corrections | F93 | Decision 10 says the daily checks are all anonymous | F8 (3.8); kept-for-later I1 | open |

## F39: A failing validate step hides the lints after it

**Status 2026-12-24: built in #590 (batch 7's code pull request), option 2, with Req 7.17.** Every step of validate's conventions job after the checkout carries the condition, held by scripts/lint-validate-steps.sh, which also refuses a `continue-on-error` or a further condition that would undo it. The Renovate config check also asks that `npm ci` and the signature check succeeded. Drill 252129ed, validate run 51606880051: 11 red steps in one run, none skipped.

**Status 2026-12-24 (main 64aaa4b0): still open, decided.** Read in the workflow: 124 steps, one with a condition, the event filter of step 28.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch7.md)): still open.** No step of the `conventions` job has gained a condition that lets it run after an earlier failure (its one `if:`, validate.yml:302, is still the event filter). The job grew from 105 to 120 steps, five of the new ones lints that stand before the probe lint.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch7.md)): still open.** No commit since 2026-12-03 gave any step of the `conventions` job a condition that lets it run after an earlier failure.

**Status 2026-12-03 (main 7c6024e): still open.** The `conventions` job is still one list of steps run in sequence. Its only `if:` is at .github/workflows/validate.yml:230, and that one is an event filter with no `always()` or `!cancelled()`. Since b233a53 more lint steps were added, and all of them come after the early steps, so a red early step hides even more. Inside the single step at :229-268 (#459/#465), three lints run and all report, but that does not change the behaviour across steps. Confidence: high. Not verified here: run the workflow.

**In short:** The validate "conventions" job is one long list of steps, and GitHub stops a job at the first red step. So when an early step fails (yamllint, the chart pins, the revocation schema), the later lints never run, and their violations are not named in that run. The job is still red, so nothing bad merges; the cost is a second round trip to learn about the next problem.

**Today (2026-12-03, main 7c6024e):**
- .github/workflows/validate.yml:12-15: one job, `conventions`; the only step `if:` is :230 (`github.event_name == 'pull_request' || github.event_name == 'push'`).
- validate.yml:22-25 yamllint, :29-33 chart pins and compat, :37-38 revocation schema, :42-43 lint-pins.sh, :189-203 the active-set lint, :280-281 lint-probes.sh.
- .github/rulesets/main_sec.json:45: the job name is a required check.
- triage/LOG.md:3841-3844 (PR #354): validation "had stopped one step short of its own".
- scripts/lint-rescan-steps.sh:11-14: the rescan keeps the opposite rule (`always()` after `scan`).
- Valkey trigger: chart/valkey/chart.yaml:54-55 `decided_at: 2026-11-23`, `review_by: 2026-12-24`. scripts/lint-compat.sh:181-184 fails once it has passed. Since #465, a moved `review_by` also needs a later `decided_at` (lint-compat.sh:176-179).
- **Example or citation since 2026-11-29:** (LOG citation still at 3841-3844). The compat-lapse day is still 2026-12-25.

**Who is affected:** The owner, reading a red run whose first named cause is not the only one. No release or consumer is affected. The review counts this as the reason Req 1.11, 1.16, 1.18 and 5.10 are only PARTIAL (see the Verdict section), and F61 depends on it.

**Options:**
1. **Leave it.** The job is red, the first failure is named, the next one shows after the fix. Docs only: none needed. Risk: the four criteria stay PARTIAL; on a compat lapse day every PR hides its own lint results until the date is renewed.
2. **Run every lint step regardless, with a lint that keeps it so.** Each lint step in `conventions` gets `if: ${{ !cancelled() }}` (the steps that install tools stay as they are, and a lint whose tool did not install refuses by name), and a small check, the twin of lint-rescan-steps.sh, fails validate when a lint step lacks it. Cost: two test-first slices (the check, then the conditions). Risk: a failed install step (yamllint's pip install also provides PyYAML for later lints, validate.yml:87-88) makes several later steps fail with noise instead of one clear line.
3. **Split the job into several jobs.** Independent jobs run in parallel and each reports alone. Cost: a restructure of validate.yml, new required checks in main_sec.json, and F32's `governance:` list (cluster 3.16) then names more jobs. More work than the finding is worth unless validate is restructured anyway.

**Decision:** [ ] 1  [x] 2  [ ] 3   Notes:

Decided 2026-12-24 (owner): option 2, code, with Req 7.17 added. Every step of validate's conventions job after the checkout runs although an earlier one failed, provided the checkout succeeded; a new lint, scripts/lint-validate-steps.sh, holds the condition on every step, the ones that install tools included, so that the suites behind them do not fail for a missing tool. Without the checkout's condition a failed checkout would turn every step red. This differs from option 2 as written in three points: the installing steps carry the condition too, it also asks that the checkout did not fail, and the step that runs the npm packages stays skipped when their signature check failed, so that no refused package is executed. The price: a red run takes as long as a green one. Plan: spec.md, "Plan 2.4, batch 7".

## F40: The lint does not check which build frontend a definition names

**Status 2026-12-24: built in #590, option 2.** scripts/lint-pins.sh compares the frontend's name whole, and asks for the digest at the end of the line's first word (found by the code's review). Drill as for F39.

**Status 2026-12-24 (main 64aaa4b0): still open, decided.** Its example run again on a copy of main; it still passes or crashes as described.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch7.md)): still open.** The pin lint still asks only for a digest on the `# syntax=` line and for that line to be line 1 (scripts/lint-pins.sh:304-318); no check anywhere compares the frontend's name.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch7.md)): still open.**

**Status 2026-12-03 (main 7c6024e): still open.** lint-pins.sh still checks only that a `# syntax=` line carries a digest and sits on line 1. Nothing compares the frontend name. #466/#469/#468 edited lint-pins.sh. Their syntax-related additions are comments saying the frontend tag "is not read" (lint-pins.sh:100-101, :856-857), plus a parity compare between variants (:938-941). Confidence: high. The probe was not run.

**In short:** Every definition starts with a `# syntax=` line naming the build frontend (the program that turns the definition into an image). The lint checks that this line exists and carries a digest, but not that it names the DHI frontend `dhi.io/build`. A definition could name another frontend, pinned by digest, and pass validate.

**Today (2026-12-03, main 7c6024e):**
- scripts/lint-pins.sh:292-298: any `# syntax=` line must carry a 64-hex digest. :300-305: a definition must have such a line on line 1. Nothing compares the name.
- renovate.json5:96: Renovate tracks only `syntax=dhi.io/...`.
- docs/user-manual.md:2774: the trust table names "Build frontend `dhi.io/build`".
- The review's probe was not repeated. The code has no name check.

**Who is affected:** Nobody today; held by review only. A frontend that cannot read the definition fails the build by accident; a re-hosted copy under another name would pass.

**Options:**
1. **Leave it.** Review holds it; a wrong frontend almost always breaks the build. Cost: none. Risk: the one real hole (a look-alike under another name) stays open.
2. **lint-pins.sh checks the frontend name.** The `# syntax=` line of a definition must name `dhi.io/build` (or a name read from one place, e.g. the policy file, so a fork can change it). Cost: one test-first slice. It fits cluster 3.12 (F5, F6, F7: the definition lints), which already reopens lint-pins.sh. Risk: low.

**Decision:** [ ] 1  [x] 2   Notes:

Decided 2026-12-24 (owner): option 2, code, with Req 1.6 reworded. scripts/lint-pins.sh requires the name dhi.io/build on a definition's `# syntax=` line, compared whole. The name stands in the lint, not in the policy file: one frontend, one reader. Plan: spec.md, "Plan 2.4, batch 7".

## F41: CONVENTIONS.md still says the drill definition declares a none proof

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch5.md)): fixed by #529 (b1f9962, 2026-12-15).** The sentence now says the reference instance declares none (docs/CONVENTIONS.md:425-427), and the policy file (`proofs: {}`, catalogue-policy.yaml:145) and the probe lint agree with it.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch5.md)): still open.** No commit since 2026-12-03 changed the sentence.

**Status 2026-12-03 (main 7c6024e): still open.** The sentence is unchanged. `git log -S'reference instance declares one'` finds no commit in b233a53..7c6024e. CONVENTIONS.md was edited by #469 and others, but this sentence was not touched. Confidence: high.

**In short:** A "none proof" is an entry saying an image has no functional test on purpose, with a reason. CONVENTIONS.md says the reference catalogue declares one, for the drill definition. The drill definition was retired, and the policy file now declares none.

**Today (2026-12-03, main 7c6024e):**
- docs/CONVENTIONS.md:412-414: "The reference instance declares one: the drill definition of task 16.2".
- catalogue-policy.yaml:135-139: "declared one ... until its retirement (task 16.16, LOG 2026-11-07)"; `proofs: {}`.
- `ls image/`: seven directories, no drill-app. docs/CONVENTIONS.md:392-393: "activates all seven".
- New since the sheet: catalogue-policy.yaml:119-122 lists drill-app in the removed list ("retired with pull request 378 (task 16.16)", #459).

**Who is affected:** A reader of the active-set section.

**Options:**
1. **Docs only.** CONVENTIONS.md:222-226 says the reference instance declared one (the drill definition) until task 16.16 and declares none today. Can ride in cluster 3.15 (F28 rewrites CONVENTIONS.md's rule markings) or 3.17 (documents). Cost: one sentence.
2. **Leave it.** The policy file is right; the sentence is history. Risk: a fork reading the conventions looks for an entry that does not exist.

**Decision:** [ ] 1  [ ] 2   Notes:

## F42: The builder contract says nothing downstream reads a definition; several steps do

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch5.md)): fixed by #568.** The same statement left in another place is corrected by the closing pull request.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch5.md)): still open.** The paragraph's wording is unchanged; it moved to docs/user-manual.md:3457-3465 ("None of them reads a definition to learn about an image", :3462). One more downstream reader came with #531 (a723e16): the start step reads the definition's version.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch5.md)): still open.** The paragraph's wording is unchanged; it moved from :2752-2757 to :3235-3243. One more downstream reader was added by #485 (7ca2272).

**Status 2026-12-03 (main 7c6024e): still open.** The contract paragraph still says no downstream plane reads a definition, and the cited readers still read `image:`, `tags:` or the directory name. The manual grew, so the lines moved. Confidence: high.

**In short:** The manual describes a "builder contract": a fork could swap the build backend, because downstream steps read only the outputs (the image digest and its SBOM), never the definition file. In fact several steps read the definition's `image:` (the published name) and `tags:` fields. A fork's new backend must keep those fields readable, and the contract does not say so.

**Today (2026-12-03, main 7c6024e):**
- docs/user-manual.md:2752-2757: "Downstream reads outputs only ... None of them reads a definition to learn about an image." (:2719-2725 lists build, Renovate, lints and the active set as readers, not the planes below.)
- scripts/compile-vex.sh:66-81: VEX product name from the definition's `image:`. :86: exceptions keyed by definition.
- scripts/enumerate-catalogue.sh:10-11, :57-64: repositories and supported tags from `image/*/image.yaml`.
- scripts/scan-image.sh:53-54: exception file keyed by definition name.
- .github/workflows/rescan.yml:1044-1055: the page's definition list reads `image:` and tags.
- scripts/check-inactive-digests.sh:78-80 and scripts/check-authenticity.sh:90-94 loop over definitions.

**Who is affected:** A fork swapping the backend. Nobody running this catalogue.

**Options:**
1. **Docs only: name what the contract also needs.** The contract's input is the definition directory, and three of its fields are read downstream: the directory name, `image:` and `tags:`. One paragraph in the manual. Risk: none.
2. **Make the planes read outputs only.** Every step listed above gets its names and tags from the registry or the attestations instead. Cost: many slices across the rescan, the VEX compiler and the scan; far more work than the finding is worth.
3. **Leave it.** Risk: a fork learns it the hard way.

**Decision:** [x] 1  [ ] 2  [ ] 3   Notes:

Decided 2026-12-18 (owner): option 1, docs only, in the documents pull request of batch 5. The builder contract's paragraph "Downstream reads outputs only" (docs/user-manual.md:3506-3514 since #565; "None of them reads a definition to learn about an image" at :3511) names what steps after the build read from a definition: the option's three fields, the directory name, `image:` and `tags:`, a fourth since #531, `vars.VERSION`, which the start-up check reads for the text the image must print (scripts/smoke.sh:98-110, called at build.yml:535 and :1253), and a fifth, the source stanza, which the rescan's daily re-check of authenticity reads by class (scripts/check-authenticity.sh:98-125: the `# authenticity:` marker and the `git+https://` source with its `checksum:`, or the tarball url template with its per-architecture sha256 pins and `SEMVER_VERSION`). Plan: spec.md, "Plan 2.4, batch 5".

## F43: The manual's list of validate checks is incomplete and out of order

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch4.md)): fixed by #565.**

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch4.md)): still open, and wider.** Since 2026-12-08 the `conventions` job gained five check steps and the battery named one of them (#507, in run order); of the job's 120 steps, 37 are neither the checkout nor a suite, and 22 of those 37 are not named. The local block (docs/user-manual.md:3197-3202) is unchanged, and the scripts table has 74 rows for 81 scripts, `lint-carried.sh` and `lint-smoke.sh` among the seven without one.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch4.md)): still open.** Since 2026-12-03 the job gained two lints (#478, #494). Both were added to the battery text, one of them out of run order, and neither to the local block. Every gap the sheet names is still there. On c8c1290 (2026-12-10): #507 added one more lint to the job and to the manual's text (lint-definition-registry.sh); its place in the order was not checked.

**Status 2026-12-03 (main 7c6024e): still open.** The battery still says "runs, in order". It gained only the lints that were added recently: lint-trust-table (#468), lint-removed and lint-vex-append (#459), lint-compat with a base (#465) and lint-time (#456). None of the review's missing items was added, and the order is still wrong: lint-vex-product is listed before lint-removed, but validate runs it later. The local block gained only lint-trust-table.sh (#468). Confidence: high for the gaps. Not verified here: diff the order item by item beyond the cases named.

**In short:** The manual says the validate job runs "in order" a list of seven or eight checks. The job runs many more, in a different order. The scripts table further down the same manual does list them.

**Today (2026-12-03, main 7c6024e):**
- docs/user-manual.md:360-405: "runs, in order": yamllint, lint-pins.sh, lint-trust-table.sh, the link check, Kyverno, lint-accepted-risk.sh, lint-vex-product.sh, lint-removed/lint-vex-append/lint-compat, lint-time.sh, unit tests, Renovate.
- Not in the battery: chart pins and compat (validate.yml:29-33), revocation schema (:37-38), lint-conventions (:57-58), lint-accounts (:78-79), render-verification --check (:104-105), lint-workflow-policy (:107-108), lint-governance-policy (:116-117), release switches (:122-123), lint-rescan-steps (:130-131), lint-rescan-reads (:159-160), lint-release-steps (:176-177), active-set (:189-203), render-tracking --check (:272-273), lint-probes (:280-281), VEX LOG citations (:338-339), ledger lint (:347-348), provenance suite (:489-497). lint-vex-product runs at :333-334, after lint-removed (:229-268).
- docs/user-manual.md:2518-2523: the local block "exactly as validate runs it" lists four lints and the unit tests.
- docs/user-manual.md:2913: the Req 1 row is unchanged.
- docs/user-manual.md:2807-2866: the scripts table lists the others.

**Who is affected:** A reader reproducing validate locally, who would skip most checks.

**Options:**
1. **Docs only: write the full list in order.** The battery and the local block list every step as validate.yml has them. Cost: docs only. Risk: the list drifts again with the next added lint (cluster 3.15 and 3.16 add several).
2. **Docs only: drop the "in order" claim and point to the source.** The battery names the kinds of check and points to validate.yml and the scripts table; the local block becomes a short loop over the scripts the job runs, or says "see validate.yml". Cost: docs only. Risk: less to read in one place.
3. **A drift check.** The local block is rendered from validate.yml and checked like render-verification.sh --check. Cost: two slices; more than the finding is worth.

**Decision:** [ ] 1  [x] 2  [ ] 3   Notes:

Decided 2026-12-18 (owner): option 2, chosen after the owner asked for examples first and saw them. The battery (docs/user-manual.md:374-442) drops its claim to list the job's checks in order and in full, and points to `.github/workflows/validate.yml` and the scripts table; the local block (:3197-3202) is called a subset of what validate runs; and the scripts table gives every script a row, so the seven without one get theirs (`check-runner-image-store.sh`, `fill-scanner-db.sh`, `go-candidates.sh`, `lint-carried.sh`, `lint-smoke.sh`, `portability-step.sh`, `smoke.sh`). Plan: spec.md, "Plan 2.4, batch 4".

## F44: Only the version part of a tag is checked

**Status 2026-12-24: built in #590, option 2.** scripts/lint-pins.sh asks for exactly three tags in the order major, major.minor, full. A definition without a `tags:` key is not judged. Drill as for F39.

**Status 2026-12-24 (main 64aaa4b0): partly fixed as before (by #469), the rest decided.** Run again on a copy of main: reversed tags pass, and so does a single alias.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch7.md)): partly fixed, as on 2026-12-03 and 2026-12-08 (by #469).** The OS part and the variant suffix are checked; the number of tags and their order are not, and build.yml:438-440 still takes the last tag as the full release tag.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch7.md)): partly fixed, as on 2026-12-03 (by #469, before the range).** The OS part and the variant suffix are checked. The number of tags and their order are not, and build.yml still takes the last tag.

**Status 2026-12-03 (main 7c6024e): partly fixed by #469.** #469 added a full tag-shape check, at scripts/lint-pins.sh:331-415 with the header at :103-112. Every tag must be `<VERSION>-alpine<M>.<m><suffix>` or its major or major.minor alias. The OS part is read from `repositories:`, and the suffix from `variant:`. That closes the OS and variant parts. The number of tags and their order are still not checked, yet build.yml still takes the last tag. Confidence: medium-high. Not verified here: run lint-pins_test.sh. Ordering inside apply-tags (#471) sorts the tags for writing, but build.yml:415 still reads the last line.

**In short:** Each image gets three tags such as `13`, `13.1` and `13.1.3`, each followed by the base OS (`-alpine3.23`) and maybe a variant. The lint checks only that a tag starts with the right version. The OS part, the variant, the number of tags and their order are not checked, yet the build takes the last tag as the full release tag.

**Today (2026-12-03, main 7c6024e):**
- scripts/lint-pins.sh:396-409: each tag is matched by shape alone. There is no count and no order check (no other script checks them either).
- .github/workflows/build.yml:413-415: "The full release tag is the third of the definition's three tags", `tail -n 1`.
- scripts/refresh-definition.sh:119-120: still the literal `alpine3.23`. A base bump that misses it now fails the lint.
- docs/CONVENTIONS.md:14-30: Naming, with the new Check sentence (#469).
- **Example or citation since 2026-11-29:** The probe `13-debian12-totally-wrong` would now fail the shape (not run).

**Who is affected:** A base bump or a reordered tag list would publish tags whose OS part lies, or make the comparator read an alias tag as the release tag.

**Options:**
1. **Covered by F28's fix, nothing more.** Cluster 3.15's lint-pins.sh slice checks the full release tag shape. Cost: none beyond F28. Risk: "shape" may be read as the one full tag only, leaving count and order to chance.
2. **Covered by F28's fix, with its scope written down.** The F28 slice is written to check, for each definition: exactly three tags; major, major.minor, full version in that order (so build.yml:382 reads the right one); the OS segment equal to the definition's base; the variant suffix equal to the directory's variant. Cost: one more test case inside the same slice. Risk: low.
3. **Leave it.** Risk: as above; F28 is decided, so this is only a choice about scope.

**Decision:** [ ] 1  [x] 2  [ ] 3   Notes:

Decided 2026-12-24 (owner): option 2, code, as a slice of its own since F28's is merged. scripts/lint-pins.sh asks for exactly three tags in the order major, major.minor, full, the order build.yml reads the full release tag by; the alpine release and the suffix are checked since #469. The naming rule in docs/CONVENTIONS.md follows in the code pull request. Plan: spec.md, "Plan 2.4, batch 7".

## F45: Two publish reasons publish without showing what changed in the package set

**Status 2026-12-21: built in #577 (batch 6's code pull request), option 2.** scripts/package-set-diff.sh names every platform whose attested list cannot be read, with its reason, and still shows the difference of the others; when the platform sets differ it names both sets and compares the platforms both sides have. A list that verifies but holds no package list, or an entry that cannot be read, counts as unreadable. The rebuild is published in each case, and the verdict file still carries one reason. Not yet run live (ledger row 2.16).

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch6.md)): still open.** scripts/package-set-diff.sh and its suite have no commit since f127ebf, the three build steps around it are identical, and run today the two reasons still end the script with one line and no diff.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch6.md)): still open.** Not changed since 2026-12-03.

**Status 2026-12-03 (main 7c6024e): still open.** scripts/package-set-diff.sh is unchanged in b233a53..7c6024e: `git log` for the path is empty. Only build.yml moved. Confidence: high.

**In short:** A nightly rebuild publishes when its package set differs from the published one, and the run then shows the difference (the "diff"). For two other reasons to publish (the platform list differs, or the published SBOM cannot be read) the script names the reason and stops without any diff. With several platforms it also stops at the first unreadable one.

**Today (2026-12-03, main 7c6024e):**
- scripts/package-set-diff.sh:128-133: `different()` writes the verdict, prints one line and exits.
- :152-155 `platform-set-differs` and :174-177 `attestation-unreadable` call it before any diff.
- :183-187: the diff is printed only when a readable published set differs.
- :38-43: the header says these cases publish "with the reason named".
- .github/workflows/build.yml:447-453: the push step `id: build`, whose comment calls it "a replay of the local one above" (the compared build at :375). Not verified whether the two can differ.

**Who is affected:** The owner reading a publish summary. No consumer.

**Options:**
1. **Leave it.** The reason is named; in the unreadable case there is no published set to compare with. Risk: none in behaviour.
2. **Show the diff for the shared platforms.** For `platform-set-differs`, diff the platforms both sides have; for `attestation-unreadable`, keep looping and name every unreadable platform, diffing the readable ones. Cost: two test-first slices. Risk: low; the verdict stays "different".
3. **Narrow Req 2.16.** "Report its package-set difference where both sets can be read, and the reason otherwise." Docs only.

**Decision:** [ ] 1  [x] 2  [ ] 3   Notes:

Decided 2026-12-21 (owner): option 2, code, with Req 2.16 reworded to match; the owner chose it over option 3, narrowing the requirement alone. scripts/package-set-diff.sh compares every platform it can: an unreadable attested list no longer ends the loop (:174-177), every unreadable platform is named and the readable ones still show their difference; when the platform sets differ (:152-155), both sets are named and the platforms both sides have are compared. The verdict stays "different" with the same reason, and every such case publishes as today. An attested list that verifies but holds no package list counts as unreadable too (slice 74b); today it stops the script with an error. Req 2.16 asks for a publish whenever equality is not shown, both platform sets when they differ, and, for each platform both sides have, the difference where the published list can be read and the reason where it cannot. Plan: spec.md, "Plan 2.4, batch 6".

## F46: The tag step moves every tag before it checks any

**Status 2026-12-03 (main 7c6024e): fixed by #471.** The single `imagetools create` is gone (`git log -S'imagetools create'` gives #471). build.yml:1399-1408 now runs scripts/apply-tags.sh. It writes each tag with `crane tag`, full version first, then reads it back with `crane digest` before writing the next, and stops at the first mismatch (apply-tags.sh header, about lines 85-100). The "tags untouched" sentence was removed (#471). docs/user-manual.md:701-711 now says a mismatch stops there, and that the mismatched tag itself counts as written. One tag can still sit on a wrong digest until the next release, and the docs say so. The manual now gives a valkey 9.1.3 example (docs/user-manual.md:713-720). lanes.md:635 replaces the old :579/:602 wording ("A stop halfway leaves the tags written on the new release ... nothing is rolled back"). Confidence: high for code and docs. Not verified here: run apply-tags_test.sh.

**In short:** At the end of a release, the tags (`13`, `13.1`, `13.1.3`) are moved to the new, signed image. The code moves all of them in one call, then reads each back and stops at the first one that points elsewhere. The manual says a mismatch leaves the tags untouched; in fact they have all moved by then.

**Today (2026-11-29, before the fix; kept as the record):**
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

**Status 2026-12-21: built in #577 (batch 6's code pull request), option 1.** The rescan's step "release switches (Req 7.7)" reads each switch by a plain assignment before it writes either, so a malformed value fails the step by name; scripts/lint-rescan-reads.sh holds the shape (rule R11).

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch6.md)): still open.** The switch step (rescan.yml:160-167) is byte for byte as at f127ebf, and run today on a malformed policy file it still exits 0 and writes empty switches.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch6.md)): still open.** Not changed since 2026-12-03.

**Status 2026-12-03 (main 7c6024e): still open.** The switch step has not changed. It still runs `echo "page=$(scripts/release-policy.sh . page)"`, so a failure of the reader inside the substitution is lost (.github/workflows/rescan.yml:136-137). The comment still says a malformed switch fails there (rescan.yml:131). rescan.yml was touched by #454, #456, #457, #458, #459, #463, #465, #467 and #468, but none of them changed this step. Confidence: high. Read the step's text only; no malformed switch was run through it.

**In short:** The daily rescan reads two switches from the policy file (is the page on, which provenance mode) through one reader script. The step's comment says a malformed switch fails there by name. It cannot: the reader runs inside `echo "page=$(...)"`, and the shell ignores a failure inside such a substitution. The step writes an empty value, the page is quietly off and the provenance check runs as `report`.

**Today (2026-12-03, main 7c6024e):**
- .github/workflows/rescan.yml:130-131: the comment "a malformed switch fails here by name (D3)".
- rescan.yml:135-137: `set -euo pipefail`, then `echo "page=$(scripts/release-policy.sh . page)"` and the same for `provenance`; the exit of the substitution is lost to `echo`.
- rescan.yml:1128 (the page upload step) and :1297 (the page job): both run only when `page == 'true'`, so an empty value skips them with the run green.
- rescan.yml:930-938: an empty mode is not `off` and not `required`, so `check=report`; then rescan-status refuses `--provenance` without a mode (triage/rescan/cmd/rescan-status/main.go:202-203), so the status step fails, not the switches step.
- .github/workflows/validate.yml:122-123: every PR refuses a malformed value, so only a change that skips validate (the admin bypass) reaches the rescan with one.
- docs/lanes.md:798 records it as an open item (the same text that was at :755).

**Who is affected:** The owner: the page silently off, and a red run named at the wrong step.

**Options:**
1. **Fix the step.** Read each switch into a variable first (`page=$(scripts/release-policy.sh . page)` on its own line, where `set -e` does stop the step), then write the output. Cost: one test-first slice (a probe with a malformed policy, or a check in lint-rescan-steps.sh that no `$(...)` sits inside an `echo` in that step). Risk: none; a malformed switch then fails the rescan early, by name.
2. **Docs only.** The comment says what lanes.md:755 says. Risk: the page can still go dark silently after a bypass.
3. **Leave it.** validate holds the value on every PR.

**Decision:** [x] 1  [ ] 2  [ ] 3   Notes:

Decided 2026-12-21 (owner): option 1, code. The rescan's step "release switches (Req 7.7)" (rescan.yml:162-167) reads each switch into a variable on its own line first, the shape build.yml:284-289 uses, so a malformed value fails the run there by name. scripts/lint-rescan-reads.sh holds the shape. Plan: spec.md, "Plan 2.4, batch 6".

## F48: The release-step lint does not see continue-on-error

**Status 2026-12-21: built in #577 (batch 6's code pull request), option 1, widened to the start-up check.** scripts/lint-release-steps.sh refuses a `continue-on-error` other than a literal false on `smokerel`, on `relscan` and on every step after it, an expression included; nine steps follow the scan today.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch6.md)): still open.** scripts/lint-release-steps.sh still reads only `if:` on the steps after `relscan` (:128-135); #531 added three more rules to it, none for `continue-on-error`, and run today it accepts the key on the scan step, on the gate step and on the new start step before the scan.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch6.md)): still open.** Not changed since 2026-12-03.

**Status 2026-12-03 (main 7c6024e): still open.** The lint's loop still reads only `if:` and checks it against the ESCAPES tuple (scripts/lint-release-steps.sh:76-87). #471 added the concurrency and tag-step rules after it, but nothing for `continue-on-error`. The release still depends on the scan's report file at the `trivy convert` step (build.yml:1223). Confidence: high. The lint's test suite was not run.

**In short:** A lint makes sure no release step can run after a failed release-time scan, by checking each later step's `if:` condition. A step can also escape a failure with `continue-on-error: true`, and the lint does not look at that key. Today the release would still stop at the next step, because that step needs the scan's report file.

**Today (2026-12-03, main 7c6024e):**
- scripts/lint-release-steps.sh:76-87: only `if:` is read, against `always()`, `failure()`, `!cancelled()`, `success() ||`; `continue-on-error` appears nowhere in the script.
- .github/workflows/build.yml:1147: the scan step `id: relscan`; no `continue-on-error` on it today (a grep finds it only at :776 and :833, the PR-side evidence steps).
- build.yml:1221-1223: a later step runs `trivy convert` on the scan's report, so a missing report fails there. Not verified by a run.

**Who is affected:** Nobody today. The lint is weaker than its rule.

**Options:**
1. **The lint also refuses `continue-on-error`** on the scan step and every step after it. Cost: one test-first slice in an existing lint and its suite. Risk: none.
2. **Leave it.** The data dependency holds the rule. Risk: a later change that removes the dependency (e.g. a step that tolerates a missing report) would open the gap with the lint green.

**Decision:** [x] 1  [ ] 2   Notes:

Decided 2026-12-21 (owner): option 1, code, widened by one step. scripts/lint-release-steps.sh refuses `continue-on-error` on the scan (`relscan`, build.yml:1262), on every step after it, and on the release's start-up check before it (`smokerel`, :1245), which #531 added after the option was written. Plan: spec.md, "Plan 2.4, batch 6".

## F49: The manual's cron table names one publish reason of several

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch4.md)): fixed by #565.** The same statement left in another place is corrected by the closing pull request.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch4.md)): still open.** Neither cell changed (docs/user-manual.md:342 and :1175). A third place gives the narrow reason: .specs/dhc-catalogue-mvp/design.md:179-180, "publishes only when the resolved package set changed".

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch4.md)): still open.** Nothing changed.

**Status 2026-12-03 (main 7c6024e): still open.** Both table cells still give the narrow reason (docs/user-manual.md:1009 and :328). #471 and others edited the manual, but not these cells. Confidence: high.

**In short:** The manual's table of scheduled runs says the nightly rebuild publishes "for every definition whose package set changed". The code also publishes when nothing is published yet, when the published SBOM cannot be read, when the platform list differs, and always under the `always` policy. The nightly section of the same manual says this correctly.

**Today (2026-12-03, main 7c6024e):**
- docs/user-manual.md:1009: "Fresh digests for every definition whose package set changed".
- docs/user-manual.md:328: "the nightly rebuilds everything and publishes on change".
- scripts/package-set-diff.sh:38-39: the reasons `package-set-differs`, `no-published-digest`, `attestation-unreadable`, `platform-set-differs`; :138 the no-published-digest case.
- .github/workflows/build.yml:439-443: publish is true unless the policy is `on-change` and the verdict is `equal`.
- docs/user-manual.md:796-805: the nightly section names the other reasons ("Different, or nothing published yet, or the `always` policy", :804).

**Who is affected:** A reader of the cron table.

**Options:**
1. **Docs only.** The two table cells say "publishes unless the package set is proven equal (see the nightly)", which is the rule in build.yml:406-411. Cost: two cells.
2. **Leave it.** The nightly section is right a few hundred lines away.

**Decision:** [x] 1  [ ] 2   Notes:

Decided 2026-12-18 (owner): option 1, docs only, in the documents pull request of batch 4. The two cells (docs/user-manual.md:342 and :1175) say a definition is published unless its package set is proven equal, pointing to the nightly paragraph (:903-918); the rule is build.yml:464-466 (the option's ":406-411" is stale). design.md:179-180 states the narrow reason too and is corrected in the same pull request. Plan: spec.md, "Plan 2.4, batch 4".

## F50: Decision 6 says attestations use --recursive, and cites retired criteria

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch5.md)): fixed by #568.**

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch5.md)): still open.** design.md:164-165 still says the attestations use `--recursive`, where build.yml:1404-1418 attests per target. The one commit on the decision since f127ebf, #551, changed a different clause.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch5.md)): still open.** `git log -L143,200:.specs/dhc-catalogue-mvp/design.md 7c6024e..origin/main` lists no commit.

**Status 2026-12-03 (main 7c6024e): still open.** design.md was edited by #471 and others, but Decision 6 still says "attest to each (`--recursive`; ...)" (.specs/dhc-catalogue-mvp/design.md:165). It still cites Req 6.36 at :143 and :161, and Req 2.20 at :183. Confidence: high. design.md:195 also cites 2.20 for the daily proof; Not verified here: judge whether that citation is right.

**In short:** Design Decision 6 says the release signs and attests "each (`--recursive`)". Only the signature uses `--recursive`; each attestation is made explicitly for each target. The same decision cites Req 6.36, which is retired, and Req 2.20, whose number now means something else.

**Today (2026-12-03, main 7c6024e):**
- .specs/dhc-catalogue-mvp/design.md:164-165: "sign the index and every platform manifest and attest to each (`--recursive`; ...)".
- .github/workflows/build.yml:1276: `cosign sign --yes --recursive "$index"`; :1258-1262 the comment says attestations are made "explicitly per target rather than relying on --recursive"; :1286-1300 one `cosign attest` per reference.
- docs/lanes.md:632 says it correctly.
- design.md:143 and :161 cite Req 6.36; .specs/dhc-catalogue-mvp/requirements.md:64 lists 6.36 as retired.
- design.md:183 cites Req 2.20 for "scan every platform manifest"; requirements.md:116 (2.20) is about which signatures and attestations count toward 2.10.
- **Example or citation since 2026-11-29:** The "as built, corrected" pattern the sheet's option 2 points to moved from design.md:317-322 to :324-332.

**Who is affected:** A reader of the design.

**Options:**
1. **Docs only: correct in place.** design.md:165 says `--recursive` for the signature, explicit per-target attestations; the citations point to today's criteria. Cost: a few lines (the right criterion numbers looked up when the fix is written).
2. **Docs only: add an "as built, corrected" note** under the decision, the pattern design.md:317-322 already uses for D3, and leave the original text as the record of what was decided. Cost: one short paragraph.
3. **Leave it.** The decision is dated history; lanes.md and the code are right.

**Decision:** [ ] 1  [x] 2  [ ] 3   Notes:

Decided 2026-12-18 (owner): option 2, docs only, in the documents pull request of batch 5. An "As built, corrected 2026-12-18" note goes under Decision 6, after its last note, the D3 note (design.md:412-425 since #565; the option's ":317-322" is stale), in the shape that note uses; the decision's own text, "attest to each (`--recursive`; ...)" at :168 and the citations at :146, :164 and :190, stays as the record of what was decided. The note says that only the signature uses `--recursive` (build.yml:1394) and each attestation is made per target (:1404-1418), that Req 6.36 is retired and its rule is part of Req 6.29 (requirements.md:102 and :260), and that the scan of every platform manifest, cited as 2.20 at :190, is Req 2.8 at release and 2.22 daily. Plan: spec.md, "Plan 2.4, batch 5".

## F51: Decision 6 still says workflows read the switches with yq

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch5.md)): fixed by #568.**

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch5.md)): still open.** design.md:259 still says "Workflows read the switches at run time with `yq`", unchanged and on the same line; the workflows read them through scripts/release-policy.sh (build.yml:284-310, rescan.yml:166-167).

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch5.md)): still open.** The sentence is unchanged and on the same line.

**Status 2026-12-03 (main 7c6024e): still open.** The sentence was not changed; it only moved from design.md:256 to :259. The build steps now read every switch through release-policy.sh, and yq remains for the registry, image and platforms. Confidence: high.

**In short:** Decision 6 says workflows read the release switches "at run time with `yq`". Since a later correction they go through one reader script, `release-policy.sh`, and the correction note in the same decision says so. Only the first sentence was not updated.

**Today (2026-12-03, main 7c6024e):**
- .specs/dhc-catalogue-mvp/design.md:259: "Workflows read the switches at run time with `yq`".
- .github/workflows/build.yml:259-260, :264 and :285, rescan.yml:136-137: `scripts/release-policy.sh`; build.yml:258 still uses yq for the registry (also :267 for the image, :294 for the platforms).
- design.md:324-332: the D3 correction says the switches "now come through one reader, `scripts/release-policy.sh`".

**Who is affected:** A reader of the design who stops before the correction.

**Options:**
1. **Docs only.** design.md:256 gains "(since D3: through `release-policy.sh`, see below)". Cost: one clause.
2. **Leave it.** The correction is in the same decision, a few dozen lines on.

**Decision:** [x] 1  [ ] 2   Notes:

Decided 2026-12-18 (owner): option 1, docs only, in the documents pull request of batch 5. The sentence "Workflows read the switches at run time with `yq`" (design.md:266 since #565; the option's ":256") points to D3's correction: the switches come through one reader, `scripts/release-policy.sh` (build.yml:284-310, rescan.yml:166-167, validate.yml:200 runs its `check`), as the D3 note says (:412-425), 146 lines on. Plan: spec.md, "Plan 2.4, batch 5".

## F52: The manual's artifact list calls BuildKit provenance the verifiable link and leaves out the SLSA statement

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch1.md)): fixed by #474.**

**Status 2026-12-03 (main 7c6024e): still open.** The artifact list still says BuildKit provenance "is what connects the SBOM's claims to verifiable materials" and still does not list the SLSA statement (docs/user-manual.md:211-214). #453 (F37) changed SECURITY.md and the recipe text, but not this list. Confidence: medium. Not verified here: re-read the full per-mode wording #453 put into SECURITY.md.

**In short:** Each image ships two provenance records: BuildKit's own (attached by the build, verified by no policy) and the SLSA statement from GitHub's provenance service (signed, checked by the recipe). The manual's list of what ships with an image presents BuildKit's as "what connects the SBOM's claims to verifiable materials" and does not list the SLSA statement. The same manual, the README and SECURITY.md say no policy verifies BuildKit's.

**Today (2026-12-03, main 7c6024e):**
- docs/user-manual.md:211-214: "Provenance (BuildKit, `mode=max`) ... This is what connects the SBOM's claims to verifiable materials".
- docs/user-manual.md:34: "BuildKit provenance" in the overview.
- docs/user-manual.md:154-158 and :181, README.md:99, SECURITY.md:146-156: BuildKit provenance is supplementary and no policy verifies it; the SLSA statement is what the recipe verifies.
- .github/workflows/build.yml:1345-1365: the SLSA statement (attest-build-provenance at :1347, then stored beside each digest), unless the mode is `off`.
- docs/user-manual.md:2659 onward: the trust-chain section.
- Related: F37 landed in #453, so F37's per-mode wording now exists, but this list does not follow it.

**Who is affected:** A consumer choosing what to verify.

**Options:**
1. **Docs only, in cluster 3.2.** The list gets two items: BuildKit provenance (always attached, what the L1 claim rests on, no policy verifies it) and the SLSA statement (when the mode is not `off`, signed, what the recipe verifies), worded to match F37's per-mode text. Cost: one paragraph, in the pull request that already rewrites these claims.
2. **Docs only, now and alone.** The same edit in the documents cluster (3.17). Risk: written before F37's wording exists, it may need a second edit.
3. **Leave it.** Risk: the one list a consumer reads first points at the record nothing verifies.

**Decision:** [x] 1  [ ] 2  [ ] 3   Notes:

Decided 2026-12-04 (owner): option 1; done in this branch.

## F53: Decision 10 says the manual's recipe runs daily; the README's copy is what runs

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch1.md)): fixed by #474.**

**Status 2026-12-03 (main 7c6024e): still open.** Decision 10 still says "the manual's consumer recipe runs verbatim daily", now at .specs/dhc-catalogue-mvp/design.md:679-680. The rescan runs the README's copy (rescan.yml:662). Confidence: medium. Not verified here: re-check that the two copies are byte-identical today.

**In short:** The consumer recipe (the commands a user runs to verify an image) appears in both the README and the manual, rendered from one source and held equal by a drift check. Decision 10 says the daily test runs "the manual's" recipe; it runs the README's. The two are the same text today, so this is wording only.

**Today (2026-12-03, main 7c6024e):**
- .specs/dhc-catalogue-mvp/design.md:679-680: "the manual's consumer recipe runs verbatim daily against one published digest".
- .github/workflows/rescan.yml:662: `consumer-smoke.sh --root . --readme README.md`.
- scripts/render-verification.sh:16 and :50: both README.md and docs/user-manual.md are rendered; validate.yml:105 runs `--check`.
- "Verbatim" is F90. F11 landed in #453 (pipefail in the published recipe, render-verification.sh:188-189).

**Who is affected:** Nobody in behaviour.

**Options:**
1. **Docs only, with F90 in cluster 3.2.** design.md:642 says "the README's consumer recipe (rendered with the manual's from one source, held equal by the drift check) runs daily", and the word "verbatim" follows whatever F90 decides. Cost: one sentence.
2. **Leave it.** The copies are byte-identical and the drift check keeps them so.

**Decision:** [x] 1  [ ] 2   Notes:

Decided 2026-12-04 (owner): option 1; done in this branch.

## F54: The documents say every built-in Renovate manager is off; two are on

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch4.md)): fixed by #565.**

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch4.md)): partly fixed, as on 2026-12-03 and 2026-12-08 (the partial fix is #469, a2af1e3).** Nothing merged since f127ebf touches the four wrong sentences (design.md:112-113, docs/user-manual.md:74, :345 and :1311), and three built-in managers are on, not two: `github-actions`, `gomod` and `npm` (renovate.json5:15).

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch4.md)): partly fixed, as on 2026-12-03 (the partial fix is #469, a2af1e3, from before that reading).** Nothing merged since changes it. Three built-ins are on, not two.

**Status 2026-12-03 (main 7c6024e): partly fixed by #469.** #469 (a2af1e3) rewrote the CONVENTIONS.md Upstream-tracking passage. It now says "three built-in managers ... every other built-in manager is off" (docs/CONVENTIONS.md:470-476). design.md:112-113, user-manual.md:1145 and user-manual.md:73 still say every built-in manager is disabled, or "custom regex managers only". The counts also moved: renovate.json5 now enables three built-ins, `npm` included since F29 (#468). Confidence: high. Not verified here: open renovate.json5:12 itself; the npm entry is inferred from its comment (:10-14) and the manual's quote at :2873.

**In short:** Renovate "managers" are the parts that find dependencies in files. The design, the conventions and the manual say every built-in manager is disabled. Two are on, on purpose (`github-actions` and `gomod`, review D4), and the same documents say so in other places.

**Today (2026-12-03, main 7c6024e):**
- renovate.json5: `enabledManagers` now includes `npm` (user-manual.md:2873 quotes `["custom.regex", "github-actions", "gomod", "npm"]`); the comment at :6-14 explains the three built-ins.
- .specs/dhc-catalogue-mvp/design.md:112-113: "custom regex managers **only** (every built-in manager disabled ...)".
- docs/user-manual.md:1145: "every built-in manager is disabled"; :73 "custom regex managers only"; :331 "over the custom managers".
- The right statements: design.md:130 (D4), CONVENTIONS.md:174-178 and :470-476, user-manual.md:2873-2876.
- **Example or citation since 2026-11-29:** The count is now three built-ins (github-actions, gomod, npm), not two, so the sheet's fix wording "plus the built-in github-actions and gomod managers" must add npm.

**Who is affected:** A reader of the design and conventions.

**Options:**
1. **Docs only, in cluster 3.13 (Renovate).** The five places say "custom regex managers, plus the built-in github-actions and gomod managers (review D4)". Cluster 3.13 (F12, F13, F14) already edits Renovate's rules and their documents. Cost: five short edits.
2. **Docs only, in the documents cluster (3.17).** Same edit, separate pull request.
3. **Leave it.** Risk: a reader concludes Actions and Go modules are untracked.

**Decision:** [x] 1  [ ] 2  [ ] 3   Notes:

Decided 2026-12-18 (owner): option 1, docs only. Cluster 3.13 merged as #467, so this goes in a pull request of its own, the documents pull request of batch 4. The four places left (design.md:112-113, docs/user-manual.md:74, :345 and :1311) say custom regex managers plus three built-in managers on purpose, `github-actions`, `gomod` and `npm`, as renovate.json5:15 enables them; the option's text named only two, and npm is on since review F29 (#468). docs/CONVENTIONS.md:513-517 already says so and is not touched. Plan: spec.md, "Plan 2.4, batch 4".

## F55: lanes.md draws a refused refresh as a dead end; Renovate still opens the pull request

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch4.md)): fixed by #565.** The same statement left in another place is corrected by the closing pull request.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch4.md)): still open.** No commit since f127ebf changed docs/lanes.md:88 or the nodes REF1 and REF2 (:106-107). Run on a copy holding the edit Renovate's manager makes (`#v1.21.4` in cert-manager-controller's definition), the refresh refused and wrote nothing, and `lint-pins.sh` then failed the edit by name.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch4.md)): still open.** No commit changed the cited lines.

**Status 2026-12-03 (main 7c6024e): still open.** #471 rewrote large parts of docs/lanes.md, but the two statements kept their wording and moved to new lines. The diagram still ends every refusal in a "nothing written" node and draws no edge from a refusal to a pull request. Confidence: high. Not verified here: read the Renovate source.

**In short:** After Renovate bumps a version, a script rewrites the fields derived from it, but first checks the upstream's authenticity signal and refuses if it fails. The lane diagram draws a refusal as "nothing written", a dead end. That is true of the script, but Renovate's own version edit is already on the branch, and Renovate opens the pull request anyway. That pull request then fails validate, so nothing reaches a consumer.

**Today (2026-12-03, main 7c6024e):**
- docs/lanes.md:88: "a failed check writes nothing"; :106-107: two nodes, REF1 and REF2, both labelled "Refused by name, nothing written · Req 3.8"; :115-121: every refusal edge ends at REF1 or REF2, and only W1, W2 and NOTASK lead to PR (:111-114).
- scripts/refresh-definition.sh:74-94: the refusals (`refuse()` at :74, the class `case` at :78-94), all before the first write, the `sed -i` at :106.
- docs/CONVENTIONS.md:527-530: "a postUpgradeTask that refuses still leaves Renovate free to open the PR carrying the manager's partial edit".
- The Renovate source (branch/index.js) is not in the worktree: not verified. The live evidence from #441 and #442 still stands; docs/user-manual.md:2989 now records that run.

**Who is affected:** A reader of the lane, who may expect no pull request after a refusal.

**Options:**
1. **Docs only, in cluster 3.13.** The two nodes say "Refused by name; Renovate still opens the pull request with its version edit and an artifact-update warning, and validate's coherence lint fails it". Cost: two diagram labels and one sentence.
2. **Leave it.** CONVENTIONS.md already admits it.

**Decision:** [x] 1  [ ] 2   Notes:

Decided 2026-12-18 (owner): option 1, docs only, in the documents pull request of batch 4 (cluster 3.13 merged as #467). docs/lanes.md:88 and the nodes REF1 and REF2 (:106-107) say that the refusal writes nothing, that Renovate still opens the pull request with its version edit, and that validate's coherence lint (`lint-pins.sh`) fails it. Plan: spec.md, "Plan 2.4, batch 4".

## F56: The README half of the compat decision is unchecked

**Status 2026-12-24: built in #590, option 2.** chart/chart.schema.yaml takes an https address with a dot in its host and a path. Drill as for F39.

**Status 2026-12-24 (main 64aaa4b0): still open, decided.** Its example run again on a copy of main; it still passes or crashes as described.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch7.md)): still open.** No script reads a chart's README for the compat decision, and `issue:` still takes any text.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch7.md)): still open.**

**Status 2026-12-03 (main 7c6024e): still open.** #465 changed scripts/lint-compat.sh and chart/chart.schema.yaml for F17 (date rules only). The lint still opens only chart.yaml, image.yaml and the policy file (scripts/lint-compat.sh:73, :91, :108, :125), and `issue` still takes any string. #469 (F28) did not mark the README half of Req 4.5 as "held at review": docs/CONVENTIONS.md:37-39 names only lint-compat's metadata check. Confidence: high. Not verified here: run the probes.

**In short:** A "compat variant" is an image with a shell added for a chart that needs one; using it needs a recorded decision. Req 4.5 asks for the decision both as chart metadata and in the chart's README. The lint checks the metadata (dates, the variant). Nothing checks the README, and the `issue` field takes any text.

**Today (2026-12-03, main 7c6024e):**
- scripts/lint-compat.sh:54-191 (the file grew from 109 lines): reads chart.yaml, the definitions and the policy file; no README is read (grep "README": no hit).
- chart/chart.schema.yaml:41: `issue: str()`, any string.
- chart/valkey/README.md:76-154: the "Compat-variant decision (Req 4.5)" section; the dated re-decision text is now around :64-83.
- docs/CONVENTIONS.md:35-39: the compat rule's "Check:" names lint-compat.sh only, and the README half is not marked as held at review.
- The review's probes were not repeated.
- **Example or citation since 2026-11-29:** (the valkey section moved, from :71-138 to :76-154)

**Who is affected:** The owner: a second compat variant could ship with no written reasoning. One variant exists today and is documented.

**Options:**
1. **Held at review, marked by F28's fix, nothing more.** The README half is written in CONVENTIONS.md as held at review, like the README deviations F28 already keeps at review. Cost: none beyond F28's marking.
2. **Schema only.** `issue:` must be a URL (a yamale regex). Cost: one small slice. Catches "n/a", not an empty README.
3. **lint-compat checks the README too.** The chart's README must have a "Compat-variant decision" section naming the variant, and `issue:` must be a URL. Cost: two test-first slices. Risk: a heading-text check is brittle against a rewording.

**Decision:** [ ] 1  [x] 2  [ ] 3   Notes:

Decided 2026-12-24 (owner): option 2, code, with Req 4.5 reworded. chart/chart.schema.yaml takes an https address for `compat.issue` and nothing else. That the README tells the decision stays held at review. Plan: spec.md, "Plan 2.4, batch 7".

## F57: cert-manager's CRD install flag is a deviation the README does not list

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch5.md)): fixed by #577 and #578.**

**Status 2026-12-22: the test's own flag goes in #578 (slice 79), the last part of option 1.** The cert-manager e2e installs with chart/cert-manager/config/values-hardened.yaml alone, and no component can carry an install argument of its own any more. Rendered from the pinned v1.21.3 archive: 6 CRDs with the overlay, 0 without its `crds` key.

**Status 2026-12-21: built in #577 (batch 6's code pull request), option 1; the test's flag goes in slice 79.** chart/cert-manager/config/values-hardened.yaml sets `crds.enabled: true`, with a row in the README's deviations table. The e2e still passes the same value itself (test/e2e/components_test.go:31) until the follow-up pull request.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch6.md)): still open.** The e2e test still passes `--set crds.enabled=true` (test/e2e/components_test.go:31), the overlay still has no `crds` key, and neither README, manual nor `chart.yaml` carries the flag.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch6.md)): still open.** Not changed since 2026-12-03.

**Status 2026-12-03 (main 7c6024e): still open.** The e2e test still passes `--set crds.enabled=true`, and the overlay still has no `crds` key. #464 (F15) rewrote the README's recipe and the manual's recipe as pull, check, render, and neither has the flag. #469 changed the "All deltas" bullet in CONVENTIONS.md into a rule about which files a chart directory may hold, which cannot see a flag in the Go code. Confidence: high

**In short:** cert-manager needs its CRDs (the custom resource types it defines) installed. The e2e test installs the chart with `--set crds.enabled=true`. The hardened overlay file does not set it, the README's deviations table does not list it, and the README's and manual's install commands leave it out. A consumer following the README gets a cert-manager without its CRDs, a setup the e2e never tests.

**Today (2026-12-03, main 7c6024e):**
- test/e2e/components_test.go:30-31: comment and `ExtraArgs: []string{"--set", "crds.enabled=true"}`; passed on at test/e2e/install_test.go:39.
- chart/cert-manager/config/values-hardened.yaml: no `crds` key (grep).
- chart/cert-manager/README.md:5-7: "All deltas live in config/values-hardened.yaml"; :11-19: the render recipe (`helm template ... -f values-hardened.yaml`) without the flag; :30-36: the deviations table without it.
- docs/CONVENTIONS.md:640-642: "All deltas live in `chart/<name>/config/values-hardened.yaml`: the allowed-files rule above refuses any other file". docs/user-manual.md:228-238: the recipe for adapted charts (`c=cert-manager` at :230) without the flag.

**Who is affected:** A consumer installing cert-manager from the README.

**Options:**
1. **Move the setting into the overlay.** `crds.enabled: true` goes into config/values-hardened.yaml with a deviations row; the e2e drops its ExtraArgs, so the test installs exactly what the README says. Cost: one slice (the e2e change; the chart render and Kyverno gate then also see the CRDs). Risk: the rendered output now includes CRD objects for the Kyverno gate (chart.yml); not measured whether any policy objects to them.
2. **Docs only.** The deviations table, the README command and the manual's command gain the flag, with the reason from components_test.go:30. Cost: docs only. Risk: the rule "all deltas live in the overlay" stays untrue, and F28's check cannot see it.
3. **Leave it.** Risk: the consumer path differs from the tested one.

**Decision:** [x] 1  [ ] 2  [ ] 3   Notes:

Decided 2026-12-21 (owner): option 1. `crds.enabled: true` moves into chart/cert-manager/config/values-hardened.yaml, with a row in the README's deviations table (chart/cert-manager/README.md:32-36), in the code pull request. The e2e drops its extra argument (test/e2e/components_test.go:30-31) in a follow-up pull request (slice 79), once main's overlay has the key; that one also touches chart/cert-manager/README.md, so that the cert-manager e2e runs and installs what the README says. Plan: spec.md, "Plan 2.4, batch 6".

## F58: Two cases skip the daily compat-lapse report

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch2.md)): fixed by #476.**

**Status 2026-12-03 (main 7c6024e): still open.** scripts/check-authenticity.sh was not touched in b233a53..7c6024e. Only the summary line in rescan.yml moved. Confidence: high. The probe was not rerun.

**In short:** The daily rescan reports each compat decision whose review-by date has passed. In two cases it reports nothing: when the active-set read refuses, the script exits before the compat loop, yet the summary shows "0 lapsed"; and when a chart.yaml does not parse, that chart is skipped with no message. Validate refuses both inputs on any pull request, so they reach main only by a direct push.

**Today (2026-12-03, main 7c6024e):**
- scripts/check-authenticity.sh:43: `set -uo pipefail`; :53: `active=$(active_definitions "$ROOT") || exit $?`, before the compat loop at :150-168.
- .github/workflows/rescan.yml:556-588: the "authenticity signals" step counts lapsed records in the jsonl (:568), which an early exit leaves empty, so the count is 0; :588 `exit "$rc"` makes that a red step. :1196: the summary still prints `${{ steps.authenticity.outputs.lapsed || 0 }} lapsed compat review-by date(s)`.
- check-authenticity.sh:154-160: a chart.yaml that does not parse leaves `review_by` empty, and `continue` skips the chart with no `::error` line.
- The review's probe was not repeated.

**Who is affected:** The owner's daily view, on the day of a bad direct push.

**Options:**
1. **Report "not evaluated", never zero.** A chart.yaml that does not parse records a refusal (an `::error` naming the chart, counted as not measured); when the script exits early, the summary prints "compat dates not evaluated" instead of 0. Cost: two test-first slices. Risk: none.
2. **Leave it.** Validate refuses both inputs; case 1 is already a red run with the reader's message.

**Decision:** [x] 1  [ ] 2   Notes:

Decided 2026-12-05 (owner): option 1. A chart.yaml that does not parse is named and counted as not evaluated; when the script stops before the compat loop the summary says the compat dates were not evaluated, never 0. Req 4.10 (new). Plan: spec.md, 'Plan 2.4, batch 2', PR A.

## F59: CONVENTIONS.md says there is no kyverno binary in the devcontainer

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch5.md)): fixed by #568.**

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch5.md)): still open.** The sentence (docs/CONVENTIONS.md:765-768) is unchanged. CI's pin moved to Kyverno 1.20.0 (#553), so the devcontainer's 1.18.2 is now two minor versions behind.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch5.md)): still open.** The sentence is unchanged.

**Status 2026-12-03 (main 7c6024e): still open.** #469 rewrote the area, and the CONVENTIONS.md diff shows this bullet re-indented with its text kept. It still says there is no kyverno binary in the devcontainer. Confidence: high. Not verified here: run `kyverno version`.

**In short:** CONVENTIONS.md says Kyverno policy tests run only in CI because the devcontainer has no kyverno binary, and that the repository's CLAUDE.md records this. The devcontainer does have kyverno (an older version than CI's pin), and CLAUDE.md says kyverno installs fine.

**Today (2026-12-03, main 7c6024e):**
- docs/CONVENTIONS.md:703-706: "(no kyverno binary in the devcontainer: an operating convention, recorded in the repository's CLAUDE.md ...)".
- /usr/local/bin/kyverno exists; /workspace/.devcontainer/Dockerfile:141 `ARG KYVERNO_VERSION=1.18.2`, :152 installs it.
- scripts/install-tool.sh:62: `KYVERNO_VERSION="1.19.2"`.
- CLAUDE.md:31: "Tools like kyverno/kind/trivy install fine from GitHub releases."

**Who is affected:** A contributor deciding whether to run policy tests locally.

**Options:**
1. **Docs only.** CONVENTIONS.md says policy tests run in CI with the pinned kyverno (install-tool.sh), and can be run locally with `scripts/install-tool.sh kyverno` (the version CI uses); the devcontainer's copy may lag. Cost: two sentences.
2. **Docs only, plus aligning the devcontainer.** As 1, and the workspace's Dockerfile moves to 1.19.2. That file is outside this repository, so it is a workspace change, not a change in this pull request series.
3. **Leave it.**

**Decision:** [x] 1  [ ] 2  [ ] 3   Notes:

Decided 2026-12-18 (owner): option 1, docs only, in the documents pull request of batch 5. docs/CONVENTIONS.md:765-768 says the policy tests run in CI with the pinned kyverno (validate.yml:156-159), that `scripts/install-tool.sh` installs the same version locally, and that the devcontainer's copy may be older. Two details the option's text lacks: here the script needs `~/.local/bin` as its second argument, the manual's form (docs/user-manual.md:3259), since without one it installs into /usr/local/bin (install-tool.sh:51), which the devcontainer's user cannot write and which holds the image's 1.18.2; and CI's version is 1.20.0 since #553 (install-tool.sh:62), not 1.19.2. Option 2, moving the devcontainer, is a workspace change and was not chosen. Plan: spec.md, "Plan 2.4, batch 5".

## F60: The hardened-app README says the image is private

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch1.md)): fixed by #474.**

**Status 2026-12-03 (main 7c6024e): still open.** chart/hardened-app/README.md was not touched in the range. The comment is unchanged. Confidence: high

**In short:** The hardened-app chart's README says installing it "needs the private image". The packages have been public since 2026-08-13.

**Today (2026-12-03, main 7c6024e):**
- chart/hardened-app/README.md:22: `helm install hardened-app chart/hardened-app # deploy (needs the private image)`.
- .github/workflows/e2e.yml:185: "The packages are PUBLIC since the 2026-08-13 go-live".
- .specs/dhc-catalogue-mvp/requirements.md:14: "remained private until the public release on 2026-08-13".
- Live visibility is checked by the owner, not read here.

**Who is affected:** A consumer who may think they need credentials.

**Options:**
1. **Docs only.** The comment drops "(needs the private image)". Cost: one line.
2. **Leave it.**

**Decision:** [x] 1  [ ] 2   Notes:

Decided 2026-12-04 (owner): option 1; done in this branch.

## F61: The none-proof report is not printed on every validation run

**Status 2026-12-24: built in #590, option 2, widened.** scripts/definition-lib.sh refuses a reason of more than one line for either kind of proof: a chart proof's second line could read as another definition's none proof (found by the code's review; Req 5.10 reworded). Drill as for F39.

**Status 2026-12-24 (main 64aaa4b0): still open, decided.** Its example run again on a copy of main; it still passes or crashes as described.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch7.md)): still open.** The probe lint and its reader are unchanged, the probe lint now stands 30th in the job (validate.yml:352-353), and two of the new earlier steps refuse a new definition's onboarding before it is reached.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch7.md)): still open.**

**Status 2026-12-03 (main 7c6024e): still open.** scripts/lint-probes.sh and scripts/definition-lib.sh were not touched in the range. The probe-lint step still has no `if:`, so F39 is not fixed. Multi-line reasons are still not refused. The "every run" wording stands in the same places, which moved. Confidence: high. The multi-line case was not probed.

**In short:** An image with no functional test declares a "none proof" with a reason, and Req 5.9 says validate prints each one by name on every run, so the gap is never silent. The line is printed by the probe lint, which does not run when an earlier validate step fails (F39) or when the policy file is malformed. A reason written on several lines is printed only up to its first line. Today no none proof is declared, so nothing is hidden.

**Today (2026-12-03, main 7c6024e):**
- scripts/lint-probes.sh:99: `lint-probes: ${n}: proof none, ${preason} (Req 5.9)`. It runs in the step at .github/workflows/validate.yml:280-281 of the conventions job (:12), which has no `if:`.
- lint-probes.sh:48-57: a malformed active set or proofs map exits before any line is printed.
- scripts/definition-lib.sh:247: one tab-joined line per entry; lint-probes.sh:61-64 reads them line by line, so a newline in a reason splits it.
- catalogue-policy.yaml:139: `proofs: {}`.
- The "every run" claim: requirements.md:186 (Req 5.9) and :31; design.md:1039, :1061, :1588, :2242; user-manual.md:549-550, :2201, :2833; CONVENTIONS.md:405; validate.yml:277-278; lint-probes.sh:25-26.

**Who is affected:** The owner's view of declared gaps, at the next onboarding. Every run that skips the line is already red.

**Options:**
1. **Leave it.** Vacuous today, and a run that skips the line is red for another reason.
2. **Follow F39, and refuse multi-line reasons.** If F39's option 2 is taken, the line prints after an earlier failure too; definition-lib.sh additionally refuses a reason containing a newline (one test-first slice). Without F39's option 2 this only fixes the multi-line case.
3. **Narrow the sentence.** Req 5.9 and the eleven places above say "on every validation run that reaches the probe lint". Docs only, but many places.

**Decision:** [ ] 1  [x] 2  [ ] 3   Notes:

Decided 2026-12-24 (owner): option 2, code, with Req 5.9 and 5.10 reworded. scripts/definition-lib.sh refuses a none proof whose reason has more than one line; F39's option 2 makes the report print after an earlier failure. Plan: spec.md, "Plan 2.4, batch 7".

## F62: A pull request changing only test/go.mod runs no e2e test, though the documents say a harness change smoke-tests

**Status 2026-12-21: built in #577 (batch 6's code pull request), option 1.** The harness pattern of e2e.yml matches `test/go.mod` and `test/go.sum`, so a pull request that changes only them runs the cluster test of the simplest component.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch6.md)): still open.** The harness pattern (e2e.yml:87-89) is unchanged, and the workflow's own selection step, run today with `test/go.mod` and `test/go.sum` changed, selects no component.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch6.md)): still open.** Not changed since 2026-12-03.

**Status 2026-12-03 (main 7c6024e): still open.** e2e.yml's harness pattern is unchanged and still does not match test/go.mod or test/go.sum. The docs still promise a smoke test when the harness changes. Confidence: high. Not verified here: check whether any test covers the inline selection.

**In short:** When the e2e harness changes, the e2e workflow adds a smoke test on the simplest component. The pattern it uses matches the harness folders but not `test/go.mod` or `test/go.sum`, the files that pin the test suite's own dependencies (e2e-framework, Ginkgo, client-go). A pull request that bumps only those runs compile, vet and unit tests, and no cluster.

**Today (2026-12-03, main 7c6024e):**
- .github/workflows/e2e.yml:87-90: the comment "When the e2e harness itself changes ... smoke-test it"; the pattern `^\.github/workflows/e2e\.yml$|^test/(e2e|checks|install|harness)/`.
- e2e.yml:94-96: an empty name list gives `any=false`; :102 the e2e job's `if:` skips it; :316 the gate (:305) accepts `skipped`.
- .github/workflows/validate.yml:541-626: the job "go module (e2e)" (gofmt, tidy check, vet, build, unit tests in test/).
- docs/user-manual.md:519-520 "a change to the harness itself smoke-tests on hardened-app"; docs/lanes.md:449 the node "a harness change adds the simplest one".
- renovate.json5:15: `enabledManagers` includes `gomod`; :455 names test/go.mod.

**Who is affected:** The suite's own dependencies can change on main without a live run.

**Options:**
1. **Widen the pattern.** `^test/go\.(mod|sum)$` joins the harness pattern, so such a pull request smoke-tests on the simplest component. Cost: one line; how it is tested is open (the selection is inline shell in e2e.yml; not verified whether any suite covers it). Risk: each test-module bump costs one kind run (minutes).
2. **Docs only.** The manual and lanes.md say a change to test/go.mod alone runs the module's unit tests, not a cluster. Risk: Renovate's gomod bumps to client-go reach main untested on a cluster.
3. **Leave it.**

**Decision:** [x] 1  [ ] 2  [ ] 3   Notes:

Decided 2026-12-21 (owner): option 1. `test/go.mod` and `test/go.sum` join the harness pattern of e2e.yml:89, so a pull request that changes only them smoke-tests on the simplest component. Plan: spec.md, "Plan 2.4, batch 6".

## F63: design.md says e2e-framework creates the kind cluster; in CI the workflow does

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch5.md)): fixed by #568.**

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch5.md)): still open.** The sentence is unchanged; it moved from design.md:1743 to :1851.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch5.md)): still open.** The sentence is unchanged; it moved from :1612 to :1743.

**Status 2026-12-03 (main 7c6024e): still open.** The design still says "e2e-framework provisions kind" (.specs/dhc-catalogue-mvp/design.md:1612). In the range, the only change to e2e.yml was #468 (pins), and the change to e2e_suite_test.go was #455 (spec coverage). Neither touched this. CI still creates the cluster and the suite attaches to it. Confidence: high. Not verified here: check whether other design.md sentences say the same thing.

**In short:** The design says the Go test library e2e-framework "provisions kind" (creates the test cluster). In CI the workflow creates the cluster with the kind command and the tests attach to it; the library creates it only on a local run.

**Today (2026-12-03, main 7c6024e):**
- .specs/dhc-catalogue-mvp/design.md:1612: "e2e-framework provisions kind".
- .github/workflows/e2e.yml:171-175: step "create kind cluster" runs `kind create cluster`, then `kind export kubeconfig`, then writes `E2E_KUBECONFIG` to GITHUB_ENV.
- test/e2e/e2e_suite_test.go:52-55 (comment) and :75-79: with `E2E_KUBECONFIG` set, the suite attaches ("the workflow owns the cluster") and only creates the namespace. :80-94: locally, e2e-framework creates and destroys the cluster (`envfuncs.CreateCluster`, `DestroyCluster`).

**Who is affected:** A reader of the design.

**Options:**
1. **Docs only.** "In CI the workflow creates the kind cluster and the suite attaches; locally e2e-framework provisions it." Cost: one sentence.
2. **Leave it.**

**Decision:** [x] 1  [ ] 2   Notes:

Decided 2026-12-18 (owner): option 1, docs only, in the documents pull request of batch 5, in two places: design.md:1858 (since #565) and the package comment of test/e2e/doc.go:1-3 ("on an ephemeral kind cluster (provisioned via sigs.k8s.io/e2e-framework)"), which says the same and was not in this entry. Both say that in CI the workflow creates the kind cluster (e2e.yml:171-175) and the suite attaches to it (test/e2e/e2e_suite_test.go:75-79), and that locally e2e-framework provisions one (:80-94). Plan: spec.md, "Plan 2.4, batch 5".

## F64: Nothing links a fix decision to a pull request

**Status 2026-12-15: fixed by #536 (batch 3's pull request A).** A cve issue filed from then on asks, in its third box, for a fix pull request that names the issue's number with no closing keyword (triage/rescan/report.go); issues filed before keep their wording.

**Status 2026-12-10 (main c8c1290): still open.** Of the three cve issues closed as fixed since September, one lists its fix: #112 (#122 names it). #107, fixed by Renovate's #111, and #325, fixed by #342, list none.

**Status 2026-12-03 (main 7c6024e): still open.** No PR in the range records a fix decision or links it to a pull request. The issue body still has only the unticked box. The lifecycle still closes issues on attested evidence. Renovate is still the only lane, and the gate's error text is unchanged apart from where it sits. Confidence: high. Not verified here: read lifecycle.go's close comment text.

**In short:** Req 6.5 says a "fix" decision (fix a finding by bumping or rebuilding) is carried out through a pull request. No file records a fix decision or which pull request carried it out. The issue has an unticked box, and the issue closes when the attested SBOMs show the finding gone, whatever the route.

**Today (2026-12-03, main 7c6024e):**
- .specs/dhc-catalogue-mvp/requirements.md:198 (6.5): "WHEN a triage decision concludes fix THE Triage Process SHALL produce a version-bump or rebuild pull request."
- triage/rescan/report.go:316: "- [ ] If a fix is warranted, open a version-bump / rebuild PR."
- .github/workflows/rescan.yml:302-312: the lifecycle closes and reopens issues on attested reports and SBOMs. :437 is `gh issue close` with the lifecycle's comment.
- renovate.json5:408-421: the grafana fix lane (Req 6.5) is `separateMinorPatch` and `separateMultipleMinor`.
- .github/workflows/build.yml:1042: the gate's error names "fix (version bump, Req 6.5)" as one way out.

**Who is affected:** The owner's audit trail. A process criterion: every change to an image reaches main through a pull request anyway (the ruleset).

**Options:**
1. **Leave it.** The ruleset makes every change a pull request, and closure is graded on evidence, which is stronger than a link. Cost: none.
2. **Narrow Req 6.5.** "A fix decision is carried out by a version-bump or rebuild pull request; the issue closes on the attested evidence" (no link required). Docs only.
3. **Record the link.** The issue (or a LOG line) names the pull request, and the lifecycle's close comment quotes it. Cost: two or three slices across the reporter and the lifecycle; more than the finding is worth.
4. **Option 2, and the pull request names the issue** (added 2026-12-10). The fix pull request names each cve issue by its number, in its description or, on a Renovate pull request, in a comment, never with a closing keyword; GitHub then lists it on the issue's page. Held at review; the issue's checkbox asks for it. Example: #122 named #112.
5. **The closing comment lists the pull requests that named the issue** (added 2026-12-10, not taken). One code step, with wrong answers: #107's would list only #148, which is not its fix.
6. **The closing comment names the pull request behind the first clean digest**, read from that digest's provenance (added 2026-12-10, not taken). Not measured; a fix that arrives through the nightly rebuild has no pull request, and digests released before 2026-11-20 carry no provenance. Two or three code steps.

**Decision:** [ ] 1  [ ] 2  [ ] 3  [x] 4  [ ] 5  [ ] 6   Notes:

Decided 2026-12-10 (owner): option 4. Req 6.5 reworded, and triage/README.md says how (the documents pull request of batch 3); the issue's checkbox (triage/rescan/report.go:316) asks for it from pull request A on. Plan: spec.md, "Plan 2.4, batch 3".

## F65: Only files named .trivyignore* count as Trivy ignore files, and temp/ and node_modules/ are skipped at any depth

**Status 2026-12-15: fixed by #536 (batch 3's pull request A), option 4 and the owner's decision B.** scripts/scan-image.sh and scripts/vex-consumer.sh start Trivy with `--config ''`, `--ignore-policy ''` and an explicit `--ignorefile`, and refuse to start it while a `TRIVY_*` variable other than `TRIVY_DB_REPOSITORY` is set, naming it (Req 6.70 reworded in #539). Measured on Trivy 0.77.0 offline: `TRIVY_IGNORE_POLICY` was the route the first two flags left open, and `TRIVY_SKIP_DIRS` and three more variables the route all three left open. Build run 49656576035 red on the drill. LOG 2026-12-15.

**Status 2026-12-10 (main c8c1290): still open.** Measured on Trivy 0.77.0 in a container: a `trivy.yaml` in the working directory is loaded by default and its `ignorefile:` key followed; `--config ''` stops the load, and `--ignorefile ''` overrides `TRIVY_IGNOREFILE`. Trivy runs in two scripts: scripts/scan-image.sh:71 (gate, release, rescan) and scripts/vex-consumer.sh:80 (portability).

**Status 2026-12-03 (main 7c6024e): still open.** The `find` is unchanged and only its line moved (by #465 and #456). It still prunes `node_modules` and `temp` at any depth and still matches only `.trivyignore*` (scripts/lint-accepted-risk.sh:82-84). No check for trivy.yaml or `ignorefile:` was added. Confidence: high for the code. Not verified here: re-run the probes or check what Trivy reads by default.

**In short:** Req 6.12 forbids any Trivy ignore file (a file that tells the scanner to hide findings) outside the accepted-risk lane. The lint finds them by name only (`.trivyignore*`) and skips every folder named `temp` or `node_modules`. A Trivy ignore file can have any name, and Trivy can be pointed at one from a config file. The gap was raised in the review of 2026-08-04 and never closed. Nothing hands Trivy such a file today.

**Today (2026-12-03, main 7c6024e):**
- scripts/lint-accepted-risk.sh:82-84: `find` prunes `.git`, `node_modules`, `temp` (at any depth) and the lane, then matches `-name '.trivyignore*'`. :80 is the error message.
- .gitignore:5 and :14: temp/ and node_modules/ are ignored.
- scripts/scan-image.sh:54: only the lane file is passed as `--ignorefile`.
- .specs/dhc-catalogue-mvp/requirements.md:204 (6.12): "IF a Trivy ignore file exists outside triage/accepted-risk/ THEN ... fail validation".
- triage/README.md:130-132: "a file by that name anywhere in the repo fails the lint". docs/CONVENTIONS.md:741-742: "rejects any Trivy ignore file living anywhere else".
- docs/archive/reviews/2026-08-04-req6-consistency.md:286-289: finding 3.7, the same gap.
- The review's probes were not repeated here.

**Who is affected:** Latent.

**Options:**
1. **Close it by what Trivy reads.** The lint stops pruning temp/ and node_modules/ (only .git and the lane), refuses a `trivy.yaml`/`trivy.yml` that sets an ignore file, and refuses any `--ignorefile` or `ignorefile:` in workflows and scripts other than the lane path in scan-image.sh. Cost: two test-first slices. Risk: a false hit on a legitimate mention in prose (limit the search to workflows, scripts and Trivy config files).
2. **Drop the pruning only.** One slice; the by-name rule then holds everywhere, the other-name hole stays.
3. **Narrow the documents and the requirement.** Req 6.12 and the two documents say "a file named .trivyignore*", and review holds other names. Docs only.
4. **Switch Trivy's own defaults off where it starts** (added 2026-12-10). Only scripts/scan-image.sh (the gate, the release, the rescan) and scripts/vex-consumer.sh (the portability check) run Trivy; both pass `--config ''` and name the ignore file explicitly, the image's exceptions file or none. Measured on Trivy 0.77.0: the first stops a `trivy.yaml` from loading, the second wins over `TRIVY_IGNOREFILE`. Example: a stray `trivy.yaml` changes no scan. Cost: one code step. Not measured: the same for `--ignore-policy`.
5. **Leave it** (added 2026-12-10).

**Decision:** [ ] 1  [ ] 2  [ ] 3  [x] 4  [ ] 5   Notes:

Decided 2026-12-10 (owner): option 4. Req 6.70 (new). Pull request A passes `--config ''` and an explicit ignore file in both scripts, and measures `--ignore-policy` before deciding whether it needs the same; the by-name check of 6.12 stays as it is. Plan: spec.md, "Plan 2.4, batch 3".

Decided 2026-12-15 (owner): B, on finding 2 of the review of pull request A (#536). Both scripts also refuse to start Trivy while a Trivy environment variable other than `TRIVY_DB_REPOSITORY` is set, naming it; Req 6.70 reworded (the environment amendment of that day). Measured: with the three flags given, `TRIVY_SKIP_DIRS` and three more variables still emptied a report. Plan: spec.md, "Pull request A, the owner's decision B of 2026-12-15".

Decided 2026-12-16 (owner): option A, on the second review of pull request A. The conversion of a scan report into the image's attestation starts Trivy the same way (scripts/convert-vuln-report.sh, called by the release and the re-attestation), and the database's address must be the declared one; Req 6.70 widened. Measured: a `trivy.yaml` with `severity: [CRITICAL]` cut a signed record of 22 findings to 6.

Decided 2026-12-16 (owner): yes to both points pull request A (#536) left open. The consumer smoke checks Trivy's environment before the published recipe; the workflow lint refuses a variable that steers a tool (`TRIVY_`, `XDG_`, `HOME`, `BASH_ENV`, an exported function) set by a job, a step or the environment file; Req 7.10 widened. Plan: spec.md, "Pull request B, the owner's answers of 2026-12-16".

## F66: The LOG citation is checked for existence, not for its evidence

**Status 2026-12-15: fixed by #536 (batch 3's pull request A), option 2.** scripts/lint-log-anchors.sh refuses a `vulnerable_code_not_in_execute_path` statement when no section it cites names its CVE id or one of its aliases, naming the citation and the CVE; the six statements of today pass. LOG 2026-12-15.

**Status 2026-12-10 (main c8c1290): partly fixed by #463, as before.** All six not-in-execute-path statements cite a section that names their CVE id; none of the six cited sections holds the `Evidence kind` line itself (it sits in the entry of 2026-12-02). A statement re-pointed to an unrelated entry still passes.

**Status 2026-12-03 (main 7c6024e): partly fixed by #463.** #463 (0856c7c, the only commit in the range that adds "Evidence kind") made lint-log-anchors.sh read the cited section. A not-in-execute-path statement now needs `Evidence kind: <kind>` in a section it cites, or a CVE-keyed line anywhere in the LOG (scripts/lint-log-anchors.sh:33-41, :84-93, :171-173). What remains: a statement can still cite an unrelated heading, and nothing checks that the cited section is about this CVE. The CVE-keyed form also lets the kind sit outside the cited section entirely. Confidence: high. Not verified here: re-run the unrelated-heading probe.

**In short:** A VEX statement saying "the vulnerable code is not in the execute path" must cite its evidence in triage/LOG.md. The lint checks only that the cited heading exists. A statement citing an unrelated heading passes.

**Today (2026-12-03, main 7c6024e):**
- scripts/lint-log-anchors.sh:102-111: `resolve()` checks a slug or a date against the headings. :151-181: every statement must have some citation that resolves. :85-93: `has_kind()` passes if the cited section names a kind, or if any `Evidence kind (<CVE>): <kind>` line exists anywhere in the LOG.
- Six statements carry `vulnerable_code_not_in_execute_path`: triage/vex/CVE-2026-100349, -100351, -100352, -100353, -42151, -84445. Each now has an `Evidence kind (CVE-...)` line at triage/LOG.md:4730-4780 (five function-table, 42151 structural).
- No check ties the cited section to the statement's CVE id.
- **Example or citation since 2026-11-29:** The lint passes today ("13 statement citation(s) resolve").

**Who is affected:** A reviewer relying on the citation.

**Options:**
1. **Covered by F22's fix, nothing more.** The cited entry must carry an evidence kind; that it is about this CVE stays with review.
2. **F22's fix, plus the CVE id.** In the same reader, the cited section must also name the statement's CVE id (or its alias). Cost: one more test-first slice in cluster 3.9. Risk: a LOG entry that names the CVE only through a GHSA alias; run the check over the six statements first.
3. **Leave it.** F22 is decided; this only chooses whether to add the CVE check.

4. **The evidence-kind line inside the cited section itself** (added 2026-12-10, not taken). All six statements fail that today; passing would mean editing six old LOG entries.

**Decision:** [ ] 1  [x] 2  [ ] 3  [ ] 4   Notes:

Decided 2026-12-10 (owner): option 2. In lint-log-anchors.sh, the section a not-in-execute-path statement cites must also name the statement's CVE id or its alias; all six statements pass. No criterion changes: 6.15 already asks for that claim's evidence. Plan: spec.md, "Plan 2.4, batch 3", pull request A.

## F67: "Never cite a module-level result" is not enforced

**Done 2026-12-15** by track go-function-presence_20261210 (#511, #517, #523, #530, #533 and the pull request of task 23.6): every Go binary read for the functions an advisory names, stripped or not; the evidence kinds follow the measurement, `callers` added; the texts corrected, the earlier readings named in LOG 2026-12-15.

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch5.md)): fixed by the track go-function-presence_20261210 (#511, #517, #523, #530, #533, #535, #538).**

**Status 2026-12-10 (main c8c1290): still open, put again twice that day.** govulncheck v1.6.0, the pin, reports a stripped binary at symbol level for every function an advisory names (its own test, `testdata/strip`), and four of the five images with Go binaries are stripped. Decided the same day: the track `go-function-presence_20261210` (#511) reads which listed functions each binary contains, inlined copies included; its pull request records the decision below.

**Status 2026-12-03 (main 7c6024e): still open.** #463 added evidence kinds but does not define `govulncheck` as a symbol- or package-level result. No check reads a statement or its LOG entry against govulncheck levels. govulncheck-report.sh was not touched in the range. Confidence: high. Not verified here: re-run the probe.

**In short:** govulncheck (Go's vulnerability checker) reports at three levels: symbol (the vulnerable function is called), package, or module only (it could not tell). Req 6.16 says a module-level result counts as "not measured" and is never cited as evidence. The report renders it that way, but nothing checks that a statement does not cite one.

**Today (2026-12-03, main 7c6024e):**
- scripts/govulncheck-report.sh:19-23: a module-level result is "not measured", and "Req 6.16 forbids citing it". :53 names the levels, :60-62 sets the rank, :73-74 collapses to the most resolved answer.
- scripts/lint-log-anchors.sh:33-41, :84-93: a `govulncheck` kind is accepted as a bare word. Nothing reads which level it rests on.
- triage/README.md:202: the module-only row says "Never citable" (prose only).
- None of today's six statements uses the `govulncheck` kind (triage/LOG.md:4730-4780).
- The review's probe was not repeated here.

**Who is affected:** A reviewer.

**Options:**
1. **Covered by F22's fix, with the kind defined.** F22's slice defines the `govulncheck` kind as a symbol- or package-level result, and the LOG entry states the level; a module-level result has no kind, so it cannot be cited. Cost: a sentence in F22's definition and one test case.
2. **Covered by F22's fix, nothing more.** The kind is named; whether a `govulncheck` entry rests on a module-level result stays with review.
3. **Leave it.**

**Decision:** none of 1 to 3. Notes: the owner, 2026-12-10, after the finding was re-read against govulncheck's source and the owner asked for the most precise measurement: route A, every Go binary read for the functions an advisory names, standalone or inlined, stripped or not; Req 6.13 to 6.16 reworded around that measurement, 6.69 added, the caller clause in 6.14. Carried out by conductor track [go-function-presence_20261210](../go-function-presence_20261210/spec.md) (task group 23).

## F68: A dead exception is not reported when a live sibling shares its id and statement

**Status 2026-12-15: fixed by #536 (batch 3's pull request A).** scripts/lint-accepted-risk.sh refuses a second entry with one id and one statement, naming both and pointing at the copy; validate run 49586961471 red on the drill commit 692eeb9. LOG 2026-12-15.

**Status 2026-12-10 (main c8c1290): still open, latent.** 16 entries, 16 distinct (id, statement) pairs. Measured: the elasticsearch entry for CVE-2026-78667 given the zipkin entry's statement word for word passes the lint, and the report then no longer names it when it suppresses nothing.

**Status 2026-12-03 (main 7c6024e): still open.** scripts/accepted-risk-report.sh was not touched in the range. It still keys liveness on (id, statement) only. lint-accepted-risk.sh still has no unique-pair rule (grep finds only a comment about another duplicate, :182). Confidence: high. Not verified here: re-run the probe.

**In short:** An accepted-risk exception that suppresses nothing is "dead" and should be reported (Req 6.26). The report treats an entry as live if any suppression carries the same CVE id and statement text; it does not compare paths. Two entries with the same id and statement but different paths would hide a dead one. Today no two entries share both.

**Today (2026-12-03, main 7c6024e):**
- scripts/accepted-risk-report.sh:76-79: "An entry is live if some suppression carries both its id and its statement", with `applied = {(cve, statement)}`. :81-91 is the report.
- triage/accepted-risk/grafana.yaml: 16 entries. Five ids appear three times each (CVE-2026-78661, -78667, -78669, -97031, -111943), and all 16 (id, statement) pairs are distinct (counted with PyYAML). So no pair is shared today.
- The 6.25 lint does not forbid a shared pair (no such check in scripts/lint-accepted-risk.sh).
- **Example or citation since 2026-11-29:** The sheet's count was wrong. At b233a53 the file was the same, and five ids (not three) appeared three times each. The conclusion (no shared pair) still holds.

**Who is affected:** Latent: the owner's view of stale exceptions.

**Options:**
1. **Make the pair unique.** lint-accepted-risk.sh refuses two entries in one file with the same id and statement, so the report's key is exact. Cost: one test-first slice. Risk: none for today's file.
2. **Compare paths in the report.** An entry is live only when a suppression of its pair hit one of its paths. Cost: one or two slices. Risk: path matching must agree with how Trivy matches paths.
3. **Leave it.** Latent.

**Decision:** [x] 1  [ ] 2  [ ] 3   Notes:

Decided 2026-12-10 (owner): option 1. lint-accepted-risk.sh refuses a second entry in one file with the same id and the same statement, naming both, so the dead-exception report's key is exact; today's file passes (16 distinct pairs). Trivy has no report of unused entries to use instead. Req 6.25 widened. Plan: spec.md, "Plan 2.4, batch 3", pull request A.

## F69: "Attested" on the page means today's document was compiled, and a skipped digest shows "not attested" though it is

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch2.md)): fixed by #480 and #481.**

**Status 2026-12-03 (main 7c6024e): still open.** The meaning of "attested" is unchanged: the template draws it from `.Document`, which is loaded from the compiled out/*.openvex.json. A digest skipped today still has no document and is drawn "not attested". The manual sentence is unchanged and has moved. Confidence: medium. Not verified here: trace whether #454 (F9, unscanned run red) changes what is published on a skip day. The page step still depends only on the status step's success.

**In short:** The catalogue page shows each digest as "attested" or "not attested". "Attested" is drawn when today's compiled OpenVEX document exists, not when an attestation was read from the registry. In practice a failed attestation withholds the whole page that day, so the page never shows "attested" wrongly. The opposite case does happen: a digest whose scan failed today is drawn "not attested", although yesterday's attestation is still on it.

**Today (2026-12-03, main 7c6024e):**
- triage/rescan/page.html.tmpl:55: "attested" when `.Document` is set. triage/rescan/status.go:598: `Document: d.Document != nil` (field at :208, "a compiled document today").
- triage/rescan/cmd/internal/inputs/inputs.go:69-82: `Document` is loaded from `<reattest>/<work>/out/*.openvex.json`.
- scripts/reattest.sh:174-184: a digest with a report missing is skipped whole. :349: `exit 1` when any digest failed. .github/workflows/rescan.yml:973 (status_previous needs reattest success), :1020 (status), :1128 (page needs status success).
- docs/user-manual.md:1530-1531: "Only the attested document is read, so the column says what the signed statement says."

**Who is affected:** A reader of the page, on a day a scan failed for one digest.

**Options:**
1. **Docs only.** The manual says what the column means: today's document for that digest; a digest not scanned today shows "not attested" even if an earlier attestation stands. Cost: two sentences.
2. **Draw the skipped case honestly.** For a digest skipped today, the page shows "attested earlier, not re-checked today" (from the re-attestation record). Cost: one or two slices in the status builder and the template.
3. **Leave it.** The same row already says "not scanned".

**Decision:** [ ] 1  [x] 2  [ ] 3   Notes:

Decided 2026-12-05 (owner): option 2; done in this branch. A digest skipped today is drawn 'attested earlier, not re-checked today' from the re-attestation record, which then carries what the registry shows on it; 'not attested' only when the registry shows no OpenVEX attestation. Req 6.64 (new). Plan: spec.md, 'Plan 2.4, batch 2', PR C. Review of PR C, 2026-12-06 (owner): the out-of-scope finding, option A, extended it to the findings' clocks (Req 6.64 amended): a skipped digest's findings keep their last published clocks, as a failed digest's do; PR D (spec.md, the same plan).

## F70: The "scanned without its VEX" safeguard can never trigger

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch2.md)): fixed by #476.**

**Status 2026-12-03 (main 7c6024e): partly fixed by #456.** #456 (64b8853, "Review of the time rule, finding 5", option A) removed `|| true`. A failed compile now skips all of the digest's manifests, records them in unscanned.tsv and counts them as failed (.github/workflows/rescan.yml:265-273). The run goes red in the final step (:1279-1283), and with no reports the digest files no issues and blocks closes. What remains: the unreachable `VEXUnresolved` path, the "unresolved, no VEX applied" summary row, and stale docs. Confidence: high for the workflow change. Medium on whether every stale doc sentence is listed.

**In short:** The rescan applies each digest's VEX document (the "not affected" decisions) when it scans. If compiling that document fails, the design says the digest is marked "unresolved, no VEX applied" and blocks every issue close. In fact the mark is set only by a report with an empty digest, which the code never writes: a failed compile writes no report, `|| true` lets the scan run without VEX, and the reporter can then file issues for findings a statement already covers.

**Today (2026-12-03, main 7c6024e):**
- triage/rescan/cmd/internal/inputs/inputs.go:97-106, triage/rescan/findings.go:52, triage/rescan/lifecycle.go:260: the `VEXUnresolved` path is still there and still unreachable.
- .github/workflows/rescan.yml:1205-1217: the summary row "unresolved, no VEX applied" is unreachable.
- .github/workflows/rescan.yml:233-234: "every path writes a report" is still there, now followed by the correction at :235-243.
- docs/user-manual.md:869 ("digest unresolved, no VEX applied") and :3095 (troubleshooting row: "the scan ran unsuppressed") are stale. .specs/dhc-catalogue-mvp/design.md:1874 says "It fails soft, scanning with no VEX applied".
- Already updated: triage/README.md:294, docs/user-manual.md:3015, design.md:2219.
- **Example or citation since 2026-11-29:** The sheet's doc lines moved and no longer match. The old README:193 and manual:564, :1748 now hold other text.

**Who is affected:** The owner. Low because validate's lints make a failing compile unlikely.

**Options:**
1. **Treat a failed compile as a failed scan.** Drop `|| true`: when the compile fails, that digest's scan is skipped and counted like a failed scan, so F9's final step names it and the run is red; with no report, the digest blocks closes and files no issues. Cost: one test-first slice in cluster 3.3. Risk: none found; the unreachable guard and summary row are then removed or reworded.
2. **Write the failure marker the design describes.** A failed compile writes a report with an empty digest, so `VEXUnresolved` fires as designed, and the reporter skips that digest. Cost: two slices (compiler, reporter fence). Risk: the scan still runs unsuppressed, wasted work.
3. **Docs only.** Remove the claim from the four documents and the comment. Risk: a failed compile can still file wrong issues.

**Decision:** [x] 1  [ ] 2  [ ] 3   Notes:

Decided 2026-12-05 (owner): finish the cleanup of option 1, whose workflow half #456 built. Remove the unreachable `VEXUnresolved` path (inputs.go, status.go, findings.go, lifecycle.go and their tests, the `--vex-reports` flag of rescan-status and rescan-lifecycle, the status step's check for the vex directory), the summary row 'unresolved, no VEX applied', and fix the stale sentences: rescan.yml's comment 'every path writes a report', docs/user-manual.md's compile-report paragraph ('digest unresolved, no VEX applied') and troubleshooting row ('the scan ran unsuppressed'), design.md's 'It fails soft, scanning with no VEX applied'. No requirement changes. Plan: spec.md, 'Plan 2.4, batch 2', PR A.

## F71: One failed re-attestation withholds the whole day's status, issue and page

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch2.md)): fixed by #480, #481 and #483.**

**Status 2026-12-03 (main 7c6024e): still open.** Nothing about this changed. When any digest fails, the script still exits 1 (scripts/reattest.sh:349). status_previous still runs only when the reattest step succeeded (.github/workflows/rescan.yml:973), and every later step and the page job still depend on it. #454 (F3) did add a new way for a digest to fail, and that failure is counted in the same total. Confidence: high. Not verified here: run reattest_test.sh.

**In short:** Each day the rescan re-attests every digest's OpenVEX document. If any one digest fails, the script exits 1, and the status, the status issue and the page are not produced that day for any definition. This is a stated design choice (the documents are the clocks' input), and the run names the failure.

**Today (2026-12-03, main 7c6024e):**
- scripts/reattest.sh:349: `[ "$failed" -eq 0 ] || exit 1`.
- .github/workflows/rescan.yml:973 (status_previous: `steps.reattest.outcome == 'success'`), then status :1020, status_publish :1100, status_upload :1117, site_upload :1128. The page job :1294-1297 needs `needs.rescan.outputs.generated != ''`, which only the status step sets (:1095, :84).
- .specs/dhc-catalogue-mvp/design.md:312-313: "a failed re-attestation still withholds the status (its documents are the clocks' input)".
- **Related fix, now built (#454, F3):** scripts/reattest.sh:252-257. When the registry shows an OpenVEX attestation, or cannot say whether there is one, and no document verifies after the retries, the script emits `::error::` and runs `failed=$((failed + 1))`. That reaches the exit at :349, so each such day withholds every definition's status. This answers the sheet's "not verified how F3 will be built".

**Who is affected:** The owner and page readers, for all definitions that day.

**Options:**
1. **Leave it.** The choice is deliberate and named; a status built on a missing document would be a guess.
2. **Withhold per digest.** The status is built for every definition, and a digest whose re-attestation failed is shown as "not re-attested today" with yesterday's clocks. Cost: three or more slices across reattest.sh, the status builder and the page. Risk: a new "partial status" state to get right; more than the finding is worth unless failures become frequent.

**Decision:** [ ] 1  [x] 2   Notes:

Decided 2026-12-05 (owner): option 2, withhold per digest; done in this branch. The status, the status issue and the page are built for every definition; a digest whose re-attestation failed shows 'not re-attested today' with its last known clocks; the run stays red naming the digest. Req 6.63 (new). Plan: spec.md, 'Plan 2.4, batch 2', PR C. Review of PR C, 2026-12-06 (owner): finding 1, option A, Req 6.63 amended: a finding last published fixed that the failed digest's report carries again reads undecided, not fixed; findings 5 and the out-of-scope finding go to two follow-up pull requests (spec.md, the review round of PR C).

## F72: The status issue body grows without limit

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch2.md)): fixed by #477.** The same statement left in another place is corrected by the closing pull request.

**Status 2026-12-03 (main 7c6024e): still open.** Fixed findings are still carried forward for ever, and the body still holds every fixed row plus the full JSON. No size guard exists: a grep of triage/rescan, the workflows and scripts for 65536, "65,536" and "body limit" finds nothing. The publish step is still a plain `gh issue edit` under `set -euo pipefail`. Confidence: high

**In short:** The daily status issue keeps every fixed finding for ever, as a table row and in the JSON block at the end of the body. GitHub limits an issue body to 65,536 characters. Once the body passes that, the daily update fails every day (by name), and the stored record stops advancing.

**Today (2026-12-03, main 7c6024e):**
- triage/rescan/status.go:733-757: rows from the previous status are carried forward; one absent today becomes "fixed" (:751) and stays.
- status.go:999-1009: a details block with one row per fixed finding; :1011-1014: the whole status as fenced JSON.
- .github/workflows/rescan.yml:1104-1106: `set -euo pipefail`, then `gh issue edit "$NUMBER" --body-file "$OUT/status/issue.md"`.
- rescan.yml:1115-1121: the status data is uploaded as the `catalogue-status` artifact (metrics.json).
- The previous status is still read from the issue body: rescan.yml:972-988 through scripts/status-issue.sh (#456 changed how the issue is looked up, not the size).
- The current size of the status issue body was not measured (no network).

**Who is affected:** Latent: the owner, once the body is large.

**Options:**
1. **Leave it.** When it fails, it fails by name.
2. **Warn before the limit.** The status step warns when the body passes a set share of 65,536 characters (for example 80 percent), so the owner decides before it breaks. Cost: one test-first slice.
3. **Bound the growth.** Fixed findings older than a set age leave the issue body and live only in the uploaded status data (rescan.yml:884-887). Cost: two or three slices; the previous-status read must then come from the artifact, a larger change.

**Decision:** [ ] 1  [ ] 2  [ ] 3   Notes: the owner's own design (below)

Decided 2026-12-05 (owner): none of the three options; the owner's own design, a monthly status issue; done in this branch. #151 (88,362 characters on 2026-12-05 by the owner's count, still updating) is closed as a legacy record, its title marked legacy; 'Catalogue status 2026-12' carries on for the rest of December; on the first run of each new month the rescan closes the previous month's issue (title kept, a closing note linking the new one) and opens 'Catalogue status YYYY-MM' with the previous status's open findings only. The rollover is done by the workflow code, the legacy step included. Req 6.66 and 6.67 (new), 6.47 reworded. Plan: spec.md, 'Plan 2.4, batch 2', PR B.

## F73: The triage READMEs say the folders start empty

**Status 2026-12-18: fixed by #512 (batch 3's documents pull request, merged 2026-12-10).** On main 3508e8ca, triage/README.md:18-21 and triage/accepted-risk/README.md:7-11 say the folder started empty and holds this catalogue's decisions, which a fork deletes, and the manual's forking notes (docs/user-manual.md:3284-3294) say the pull request that moves the namespace deletes the statements and the exception files, with the reason measured on 2026-12-10.

**Status 2026-12-10 (main c8c1290): still open.** 12 statement files with 18 claims, and 16 exceptions. Measured on a copy moved to another namespace by the manual's recipe: the inherited statements fail lint-vex-product 18 times when kept and lint-vex-append 18 times when re-pointed, and pass when deleted (Req 6.22's removed-list exception); grafana.yaml kept fails 16 times from 2026-12-12.

**Status 2026-12-03 (main 7c6024e): still open.** Both sentences are unchanged. #456 touched triage/accepted-risk/README.md, but not these lines. Confidence: high

**In short:** triage/README.md and triage/accepted-risk/README.md say their folders "start empty". They hold 12 VEX documents and 16 exception entries, and a fork inherits them.

**Today (2026-12-03, main 7c6024e):**
- triage/README.md:15-16: "It starts empty: nothing is excused until a triage decision is made."
- triage/accepted-risk/README.md:7-8: "**Starts empty, and that is the correct default**".
- `ls triage/vex`: 12 documents. triage/accepted-risk/ holds only grafana.yaml, with 16 entries (`- id:` lines).

**Who is affected:** A fork, which may not expect inherited decisions about images it may not build.

**Options:**
1. **Docs only.** Both say "started empty; holds this catalogue's decisions; a fork removes the ones for images it does not build". Cost: two sentences.
2. **Leave it.** The sentences describe the principle.

**Decision:** [x] 1  [ ] 2   Notes:

An option 3 put on 2026-12-10, the check skipping the exceptions of a definition outside the active set, was dropped the same day: a fork can already delete the file, and grafana is in the active set again since 2026-11-10.

Decided 2026-12-10 (owner): option 1. Done in the documents pull request of batch 3: both READMEs say the folder started empty and holds this catalogue's decisions, and the manual's forking notes say the pull request that moves the namespace deletes the statements and the exception files, with the measured reason.

## F74: triage/README.md says the Trivy gate consumes triage/vex/

**Status 2026-12-18: fixed by #512 (batch 3's documents pull request, merged 2026-12-10).** On main 3508e8ca, the three places in triage/README.md say Trivy reads what `scripts/compile-vex.sh` compiled for the digest and never the folder itself: :15-18 for the gate, the release and the rescan, :184-186 in the scan gate's first step, and :304-307 in the rescan's first step ("compiled per digest as for the gate").

**Status 2026-12-10 (main c8c1290): still open.** triage/README.md:15, :140 and :212 say Trivy reads triage/vex/; :486 states the right model. Trivy reads only the document compile-vex.sh writes per digest (build.yml:600, :1175, :1263; rescan.yml:292).

**Status 2026-12-03 (main 7c6024e): still open.** The three imprecise places are unchanged in wording; only their line numbers moved. The correct model still appears further down the README. Confidence: high

**In short:** triage/README.md says the folder of VEX documents is "consumed by the Trivy scan gate" and that Trivy reads it via `--vex`. Trivy never reads that folder: a script compiles it into per-digest documents first, and Trivy reads those. The README also leaves out the release and the rescan, which use it too. The README states the right model further down.

**Today (2026-12-03, main 7c6024e):**
- triage/README.md:15 ("consumed by the **Trivy scan gate**"), :140-142 ("consuming `triage/vex/` via `--vex`"), :212 (the rescan, "honouring `triage/vex/`"; was :172).
- .github/workflows/build.yml:564-565: "triage/vex/ is source and is never handed to a scanner". :588: the gate compiles it. scripts/scan-image.sh:47-50 passes one `--vex` per compiled file.
- build.yml:1163 and :1251 (release) and rescan.yml:266 (rescan) compile it too.
- triage/README.md:478: "What you write here is source. A scanner never sees it."

**Who is affected:** A reader of the README.

**Options:**
1. **Docs only.** The three places say "compiled per digest by compile-vex.sh for the PR gate, the release and the rescan; Trivy reads the compiled document". Cost: three short edits.
2. **Leave it.** The re-check called it imprecise, not wrong about who uses the files.

**Decision:** [x] 1  [ ] 2   Notes:

Decided 2026-12-10 (owner): option 1. Done in the documents pull request of batch 3: the three places say Trivy reads what compile-vex.sh compiled for the digest, in the gate, the release and the rescan. Handing the folder to Trivy unchanged was ruled out: build.yml:575-581 measured a statement naming the tag suppressing nothing.

## F75: triage/README.md says scan and feed failures soft-fail; a KEV failure fails the run

**Status 2026-12-03 (main 7c6024e): fixed by #454 and #457.** #454 removed "Scan and feed failures soft-fail (skip + warn)" (checked with `git log -S`). In its place, triage/README.md:290-293 says a failed scan is skipped, counted, and the last step fails the run, and :298-300 says reads fail by name. #457 added the KEV and EPSS text at :300-309: without a usable KEV catalogue the run fails and no issue or status is published; a failed EPSS lookup files `unavailable (lookup failed on <date>)` and the run warns. Confidence: high. The enumeration's hard failure is not named in that paragraph, but nothing there contradicts it.

**In short:** triage/README.md says scan and feed failures "soft-fail (skip and warn)". A failed KEV feed fails the run by name and withholds the issues and status; the enumeration hard-fails too. Scans and the EPSS lookup do soft-fail today, but decided fixes change both.

**Today (2026-11-29, before the fix; kept as the record):**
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

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch2.md)): fixed by #477, its last part by the track's closing pull request.** docs/lanes.md still drew the duplicate check as reading open issues alone.

**Status 2026-12-03 (main 7c6024e): partly fixed by #457.** Both documents now say "finding id, a CVE or a GHSA advisory": triage/README.md:249-251 and docs/user-manual.md:1237-1238, both changed by 5ea5ac0 (#457). The duplicate check still reads only open issues, so the code half of the finding is still there. Confidence: high. Not verified here: trace whether the reporter excludes ids of closed issues by any other route; found none.

**In short:** The documents say the rescan files "one issue per CVE". It files one per scanner id, which can be a CVE or a GHSA advisory id. The duplicate check reads only open issues (up to 500); on a day the lifecycle withholds reopens, a finding whose issue is closed gets a second, new issue.

**Today (2026-12-03, main 7c6024e):**
- triage/rescan/report.go:146-149: findings grouped by `v.VulnerabilityID`.
- .github/workflows/rescan.yml:774-778: the marker carries the scanner's id (CVE or GHSA). :784 reads it through scripts/open-cve-issues.sh, which at :62 runs `gh issue list --state open --label cve --limit 500`.
- scripts/open-cve-issues.sh:64-67: a list at the 500 limit now fails by name, no longer read as complete (#454, F24).
- rescan.yml:410-420: when some digests were not re-attested, closes and reopens are withheld that day. The duplicate check still ignores closed issues, so a finding whose issue is closed can still be filed as a second issue.
- docs/lanes.md:917: "one issue per new finding" (right).

**Who is affected:** A reader of the README; and the owner, who may see a duplicate issue after a day with withheld reopens.

**Options:**
1. **Docs only.** "One issue per scanner id (a CVE or GHSA id)". Cost: two sentences.
2. **Docs, and dedup against closed issues too.** The read at :630 lists open and closed `cve` issues, so a closed issue's finding is not refiled (the lifecycle reopens it on an attested day). Cost: one test-first slice, in cluster 3.3 beside F24's change to the same line. Risk: the list grows with closed issues, so the 500 limit needs raising or paging.
3. **Leave it.**

**Decision:** [ ] 1  [x] 2  [ ] 3   Notes:

Decided 2026-12-05 (owner): option 2; done in this branch. The duplicate check reads open and closed cve issues, every page, so a closed issue's finding is never filed again; the lifecycle reopens that issue on an attested day. Req 6.65 (new). Plan: spec.md, 'Plan 2.4, batch 2', PR B.

## F77: The documents say an expired exception reddens only the affected pull request; it reddens every one

**Status 2026-12-18: fixed by #512 (batch 3's documents pull request, merged 2026-12-10).** On main 3508e8ca, the three places say the cron announces a lapse in the warning window and that from `expired_at` on validate's exception lint fails every pull request: triage/README.md:419-425 and docs/user-manual.md:2634-2638, which add that this lasts until the entry is decided again or removed and that a pull request building the image fails at the scan gate too, and the comment above rescan.yml's step "accepted-risk expiries" (:721-727).

**Status 2026-12-10 (main c8c1290): still open.** Measured: the exception lint passes with `DHC_TODAY=2026-12-11` and fails with 16 errors on 2026-12-12, the day all 16 grafana entries lapse. The three wrong sentences were triage/README.md:324-326, the comment at .github/workflows/rescan.yml:712-716 and docs/user-manual.md:2489-2491; the documents pull request of batch 3 corrects them.

**Status 2026-12-03 (main 7c6024e): still open.** The three wrong sentences are unchanged. #465 (F20) added correct sentences right next to two of them, so those documents now contradict themselves: rescan.yml:692-693 and docs/user-manual.md:2011-2012 ("`validate` already fails every pull request on it"). Confidence: high

**In short:** The documents say expiry is raised by the daily rescan because reddening whichever pull request runs that day "would blame the wrong change", and that only "the next affected PR goes red". In fact validate's lint fails every pull request from the day after expiry, whatever it touches. The behaviour is louder than the documents say, not quieter.

**Today (2026-12-03, main 7c6024e):**
- triage/README.md:316-318, .github/workflows/rescan.yml:672-676 (comment), docs/user-manual.md:2005-2007 ("the next affected PR goes red").
- .github/workflows/validate.yml:4: `pull_request` with no paths filter; :94-95 runs lint-accepted-risk.sh in job `conventions` (:12-13), the required check "yamllint, pin lint, policy tests" (.github/rulesets/main_sec.json:45).
- scripts/lint-accepted-risk.sh:224-225: an entry with `expired(expiry, today)` is an `::error` ("has lapsed"); :282 exits 1.
- Seen live: docs/live-evidence.md:161 (validate run 40500526721); .specs/dhc-catalogue-mvp/tasks.md:455.
- **Example or citation since 2026-11-29:** The live-evidence row moved from :150 to :161 and tasks.md from :454 to :455. Since #456 the error fires on the expiry day itself, no longer only the day after.

**Who is affected:** The owner, reading a red validate on an unrelated pull request.

**Options:**
1. **Docs only.** The three places say: the rescan warns inside the 14-day window; from the day after expiry, validate fails every pull request at the exception lint until the entry is re-decided or removed, and the scan gate fails pull requests that build the image. Cost: three short edits.
2. **Make the code match the documents.** On a pull request that does not touch the exception file or the image, a past expiry is a warning, not an error. Cost: one or two slices. Risk: a lapsed acceptance can sit unnoticed longer, against the purpose of Req 6.11.

**Decision:** [x] 1  [ ] 2   Notes:

Options added when put again on 2026-12-10, not taken: 3, the expiry check in a job of its own that is not required, red on every pull request but no bar to merging; 4, leave it.

Decided 2026-12-10 (owner): option 1. The three places say that the cron announces a lapse in the warning window, and that from `expired_at` on, the first day without coverage, validate fails every pull request at the exception lint until the entry is decided again or removed, and a pull request building the image fails at the scan gate too. Done in the documents pull request of batch 3.

## F78: "One implementation of expired" is at least four

**Status 2026-12-03 (main 7c6024e): fixed by #456.** The owner decided on 2026-12-01 to use Trivy's reading. One comparison, `expired()` in scripts/days.py:64-70 (`today >= day`), is now called by scripts/lint-accepted-risk.sh:224, scripts/check-exceptions.sh:240 and scripts/compile-vex.sh:384. The docs were rewritten to match (triage/README.md:312-315, docs/lanes.md:899), and the tasks/todo.md:122 item is ticked with "DECIDED ... Trivy's reading holds product wide". Triage/LOG.md:3476-3487 (the drill's one-day difference) and docs/live-evidence.md:187 are unchanged history. One leftover: the comment at rescan.yml:678-679 still says "one implementation of expired", which is now true in effect, since Trivy and days.py agree. Confidence: high. Not verified here: run days_test.sh.

**In short:** The documents say the daily expiry notice reuses the lint, so there is "one implementation of expired" and the notice can never disagree with the gate. In fact four things decide expiry: Trivy itself, the lint, the VEX compiler and the exception-tier check. Trivy stops honouring an entry at midnight UTC of its expiry day; the three scripts keep it live through that day. They disagreed for one day in the live drill. The difference costs mismatched notes, not coverage.

**Today (2026-11-29, before the fix; kept as the record):**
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

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch4.md)): fixed by #565.** The same statement left in another place is corrected by the closing pull request.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch4.md)): still open.** The scan-gate list (docs/user-manual.md:443-574) gained text in four places since 2026-12-08 but still has no item for the tier step (build.yml:1089), and item 5 still writes the range as a fixed `HIGH,CRITICAL` (:499).

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch4.md)): still open.** Nothing changed.

**Status 2026-12-03 (main 7c6024e): still open.** The scan-gate list in the manual still has no step for the exception tiers. It runs from docs/user-manual.md:412 to about :486 and now has 9 steps, because step 9 "Evidence gates" (:477-486) was added. Step 5 still says "one Trivy run over `HIGH,CRITICAL`" (:449-450). The workflow step exists at .github/workflows/build.yml:1011-1023 and fails closed at :1018-1021. In the manual it shows up only in the troubleshooting rows (:3030, :3086) and the scripts table (:2811). Confidence: high. Read the whole list from :412 to :486.

**In short:** The manual lists the steps of the pull request scan gate. It leaves out the step that checks each accepted-risk exception against its time limit, which depends on whether CISA lists the CVE as exploited (the KEV feed), and which fails the pull request when the KEV feed is down. It also writes the severity range as a fixed "HIGH,CRITICAL", where the policy file declares it.

**Today (2026-12-03, main 7c6024e):**
- docs/user-manual.md:412-486: the section "build", the scan gate, steps 1 to 9 (9 is the evidence gates). None of them is the KEV exception-tier step. :449-450: "one Trivy run over `HIGH,CRITICAL`".
- .github/workflows/build.yml:1005-1023: the step "exception tiers against KEV (Req 6.50)". It fails closed when the feed is unavailable (:1017-1021) and runs `check-exceptions.sh gate` (:1022).
- The manual names check-exceptions.sh only in the scripts table (docs/user-manual.md:2811) and in the troubleshooting rows (:3030, :3075, :3086). docs/lanes.md:376 and :405 draw the step, and :360 describes it.
- **Example or citation since 2026-11-29:** (the sheet gives no example).

**Who is affected:** A reader of the manual: that step can fail a pull request.

**Options:**
1. **Docs only.** A step for the exception tiers (with the fail-closed KEV fetch) goes into the list, and :380 says "over the policy file's decision aperture (HIGH and CRITICAL here)". Cost: one paragraph. Fits cluster 3.6 (F18, F19, F26: KEV and EPSS), which changes the KEV readers.
2. **Leave it.** lanes.md draws it.

**Decision:** [x] 1  [ ] 2   Notes:

Decided 2026-12-18 (owner): option 1, docs only. Cluster 3.6 merged as #457, so this goes in a pull request of its own, the documents pull request of batch 4. The manual's scan-gate list gains an item for build.yml's step "exception tiers against KEV (Req 6.50)", with its fail-closed KEV fetch, between "Grype second opinion" (7) and "Gate" (8); the items after it are renumbered, and item 6's "the evidence gate in item 9" (docs/user-manual.md:548) follows. Item 5's range (:499, the option's ":380") says the policy file's decision aperture (HIGH and CRITICAL here). Plan: spec.md, "Plan 2.4, batch 4".

## F80: design.md says a drill run publishes attestations only

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch2.md)): fixed by #476.**

**Status 2026-12-03 (main 7c6024e): still open.** The sentence has not changed. It now sits at .specs/dhc-catalogue-mvp/design.md:2284 (it was at :1744). The rescan still runs enrich, report, status and page after a `kev-synthetic` fetch, and the manual's per-drill account is still correct at docs/user-manual.md:1012-1023. Confidence: high for the text. Not verified here: re-trace every `if:` chain for the kev-outage case.

**In short:** The rescan can be run as a "drill" that swaps the KEV feed for a test one. The design says a drill run publishes attestations only, and the issues, status and page wait for the next scheduled run. With the `kev-synthetic` drill the issues, status and page all run; with `kev-outage` the issue set and status are withheld but issue closes and supply-chain issues still happen. The manual says this correctly.

**Today (2026-12-03, main 7c6024e):**
- .specs/dhc-catalogue-mvp/design.md:2284: "A drill run is red by name and publishes attestations only: the issue set, the status and the page wait for the next scheduled run."
- .github/workflows/rescan.yml:497-516: the substituted feed is fetched like the real one (the curl at :509). The enrich step (:727), the issue set (:847), the status (:1018) and the page (:1126 artifact, :1294 job) follow as on any run. The lifecycle steps at :313-397 run before the fetch.
- docs/user-manual.md:1012-1023: `kev-outage` publishes no issue set, status or page; `kev-synthetic` publishes them with that feed's KEV column.

**Who is affected:** A reader of the design.

**Options:**
1. **Docs only.** design.md:1744 says what the manual says, per drill. Cost: two sentences.
2. **Leave it.**

**Decision:** [x] 1  [ ] 2   Notes:

Decided 2026-12-05 (owner): option 1. design.md says what each drill publishes, as the manual does. Plan: spec.md, 'Plan 2.4, batch 2', PR A.

## F81: The manual says a Pages dashboard does not exist yet

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch2.md)): fixed by #476, restored by the track's closing pull request.** #579 had rewritten the section and dropped the sentence that a fuller website is not built.

**Status 2026-12-03 (main 7c6024e): still open.** The sentence has not changed. It moved from :859-860 to docs/user-manual.md:1538-1539. The page is still built and deployed. Confidence: high.

**In short:** One sentence in the manual says "A Pages dashboard, if one is ever wanted, is presentation over that JSON". The catalogue page exists and is deployed daily, and the same manual describes it.

**Today (2026-12-03, main 7c6024e):**
- docs/user-manual.md:1538-1539: "A Pages dashboard, if one is ever wanted, is presentation over that JSON and nothing else."
- .github/workflows/rescan.yml:1126 (the step "upload the catalogue page"), plus the `page` job at :1294 and its deploy step at :1306.
- docs/user-manual.md:1657 onward: "The catalogue page".

**Who is affected:** A reader of the manual.

**Options:**
1. **Docs only.** "The catalogue page (below) is presentation over that JSON and nothing else", with a link. Cost: one sentence.
2. **Leave it.**

**Decision:** [x] 1  [ ] 2   Notes:

Decided 2026-12-05 (owner): option 1, widened. The manual tells the simple catalogue page that exists today (one page rendered daily from the status JSON and deployed to GitHub Pages) apart from a fuller website, which is not built (for example a page per image, or the history of the clocks), so a reader knows which one a sentence means. Plan: spec.md, 'Plan 2.4, batch 2', PR A.

## F82: yamllint skips three paths

**Status 2026-12-24: done by #588 (batch 7's documents pull request, merged 2026-12-24), option 3.** `.yamllint.yaml` gives a reason for each of the four skipped paths; docs/lanes.md names all four.

**Status 2026-12-24 (main 64aaa4b0): still open, decided.** Run on a copy: with `data/` checked, nine errors, all in the files #559 keeps broken on purpose.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch7.md)): still open, and wider.** The ignore list (.yamllint.yaml:17-22) holds a fourth path, `policies/pod-security-vpol/`, since #543, and `data/` holds YAML since #559, nine of its files YAML that does not parse (the record of that measurement).

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch7.md)): still open.**

**Status 2026-12-03 (main 7c6024e): still open.** .yamllint.yaml has no commits in the range and is unchanged. Req 7.2 is unchanged at .specs/dhc-catalogue-mvp/requirements.md:256. Confidence: high.

**In short:** yamllint (a YAML style and syntax checker) runs on the whole repository but is told to skip `data/`, `temp/` and the chart template folders. The templates are Go templates, not YAML, and are checked by rendering. `data/` holds no YAML today, and `temp/` does not exist.

**Today (2026-12-03, main 7c6024e):**
- .yamllint.yaml:17-20: `ignore:` data/, temp/, chart/*/templates/.
- .github/workflows/validate.yml:22-25: `yamllint .`.
- `git ls-files data`: no .yaml or .yml file. `temp/` does not exist in the worktree, and .gitignore:5 ignores it.

**Who is affected:** Nobody today; a future research input could merge malformed.

**Options:**
1. **Leave it.** Each skip has a reason (templates are not YAML; data/ is research input; temp/ is ignored by git).
2. **Lint data/ too.** Remove `data/` from the ignore list. Cost: one line; a future malformed research file then fails validate.
3. **Docs only.** Req 7.2's ledger row or the conventions name the three skips and why.

**Decision:** [ ] 1  [ ] 2  [x] 3   Notes:

Decided 2026-12-24 (owner): option 3, documents only, with Req 7.2 reworded. `.yamllint.yaml` gives the reason for each of the four skipped paths, and docs/lanes.md names all four. Plan: spec.md, "Plan 2.4, batch 7".

## F83: A string permissions block crashes the workflow lint instead of naming the value

**Status 2026-12-24: built in #590, option 1.** scripts/lint-workflow-policy.sh names the workflow, the place and the word, for the workflow and for its declaration. Drill as for F39, on the declared side.

**Status 2026-12-24 (main 64aaa4b0): still open, decided.** Its example run again on a copy of main; it still passes or crashes as described.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch7.md)): still open.** scripts/lint-workflow-policy.sh grew by three readers since 2026-12-08, but `diff_perms` (:409-416) still calls `.get` on whatever the block holds.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch7.md)): still open.** Reproduced on c8c1290 on 2026-12-10: `permissions: read-all` in rescan.yml gives `AttributeError: 'str' object has no attribute 'get'` and no `::error` line.

**Status 2026-12-03 (main 7c6024e): still open.** scripts/lint-workflow-policy.sh has no commits in the range. Probe repeated on 2026-12-03 on a scratch copy of HEAD with `permissions: write-all` in e2e.yml: it printed `AttributeError: 'str' object has no attribute 'get'` from diff_perms and exited 1, with no `::error` line. Confidence: high, reproduced.

**In short:** A workflow can set `permissions: write-all` or `read-all` (a string) instead of a list of scopes. The workflow-policy lint assumes a list and crashes with a Python error, so the run is red but no line names the value. No workflow uses the string form today.

**Today (2026-12-03, main 7c6024e):**
- scripts/lint-workflow-policy.sh:101-108: `diff_perms` calls `.get` on the value (`actual = actual or {}`, then `actual.get(k)`). :110 calls it on the workflow's `permissions`, and :119 calls it on each job's.
- docs/lanes.md:184: "Each fails naming the value, file or entry that differs." (it was at :176)
- Probe repeated 2026-12-03 on a scratch copy: a traceback, exit 1, no `::error` line. No workflow uses the string form.

**Who is affected:** The owner: a red run with a traceback.

**Options:**
1. **Name the value.** A permissions value that is not a map fails with an `::error` naming the workflow and the value ("permissions must be a map of scopes; found 'write-all'"). Cost: one test-first slice. Risk: none.
2. **Leave it.** It is red either way; nobody writes the string form here.

**Decision:** [x] 1  [ ] 2   Notes:

Decided 2026-12-24 (owner): option 1, code, no new wording (Req 7.10 already asks the value to be named). scripts/lint-workflow-policy.sh names the workflow, the place and the value when a permissions block is one word. Plan: spec.md, "Plan 2.4, batch 7".

## F84: govulncheck's checksum is not recorded here

**Status 2026-12-03 (main 7c6024e): fixed by #468.** #468 (13ce0e3) reworded Req 7.5 (.specs/dhc-catalogue-mvp/requirements.md:259). A Go toolchain or Go module fetched by the go command is now verified "against the Go checksum database". The amendment note at :54 names F84. This is the sheet's option 1. The trust table row at docs/user-manual.md:2786 also cites "Req 7.5; review F30, F84". CONVENTIONS now sits at docs/CONVENTIONS.md:146, and the pin at .github/workflows/build.yml:836-840 with the install at :854. There is a new caveat (requirements.md:54, user-manual.md:2786): govulncheck compiles on the runner's preinstalled Go, which the toolchain pin does not cover. Confidence: high. This is a docs fix and the code is unchanged, as option 1 intended.

**In short:** Req 7.5 asks for every executable's checksum to be recorded in this repository. govulncheck is installed with `go install ...@v1.6.0`; its checksum control is Go's public checksum database (sumdb), not a file in the repository. The documents say so, and the step does not gate anything.

**Today (2026-11-29, before the fix; kept as the record):**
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

**Status 2026-12-21: done by #575 (batch 6's documents pull request, merged 2026-12-21), option 1.** Req 7.6 says a new major version of a pinned tool waits for approval on the Dependency Dashboard; Renovate's rule is unchanged.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch6.md)): still open.** Both requirement sentences (Req 3.4 and 7.6) and the rule are as on 2026-12-08; the comment beside the rule now names a second live case.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch6.md)): still open.** Both requirement sentences and the rule are as on 2026-12-03.

**Status 2026-12-03 (main 7c6024e): still open.** Req 7.6 is unchanged at .specs/dhc-catalogue-mvp/requirements.md:260. The major rule still applies to every dependency, with no scope. Confidence: high.

**In short:** Req 7.6 says every pinned tool's updater opens a pull request for a newer version. Req 3.4 says a new major version waits for approval on Renovate's Dependency Dashboard instead. The Renovate rule applies 3.4 to every dependency, tools included, so the two requirements conflict as written. cosign v3 is the live case.

**Today (2026-12-03, main 7c6024e):**
- renovate.json5:403-407: `matchUpdateTypes: ["major"]`, `dependencyDashboardApproval: true`, no scope. :207-208 says the renovate major is staged the same way.
- scripts/install-tool.sh:85-87: cosign stays on v2; "v3 changes the bundle and stays behind the major gate".
- **Example or citation since 2026-11-29:** (cosign v3).

**Who is affected:** The owner: two requirements that cannot both be met.

**Options:**
1. **Narrow Req 7.6.** "... opens a pull request for a newer version, a new major behind dashboard approval (Req 3.4)". Docs only.
2. **Exempt tools from the major gate.** The rule gets a scope so tool pins open major pull requests directly. Cost: one slice with a managers.test.mjs fixture. Risk: cosign v3 and similar majors arrive as pull requests that must be closed by hand until the tool is ready.
3. **Leave it.** The comment at renovate.json5:337 explains it.

**Decision:** [x] 1  [ ] 2  [ ] 3   Notes:

Decided 2026-12-21 (owner): option 1, docs only, in the documents pull request of batch 6. Req 7.6 says a new major version waits for Dependency Dashboard approval (Req 3.4); Renovate's rule (renovate.json5:402-407) stays. Example: cosign v3, held until the re-measure of 2027-03-01 (docs/CONVENTIONS.md:904, register row M5). Plan: spec.md, "Plan 2.4, batch 6".

## F86: Two dispatch inputs have no allowed values, and drill substitutes are checked only at dispatch

**Status 2026-12-21: built in #577 (batch 6's code pull request), option 1.** scripts/lint-workflow-policy.sh refuses a `drill` option other than `none` without an address under `triage.drills`, an address no option offers, and an address named `none`. Validate run 50828021606 red on the drill commit 8949dd67. Req 7.7 admits the two free-text inputs since #575.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch6.md)): still open.** Req 7.7's sentence grew three more times, but its clause on dispatch inputs and drills is unchanged; the two inputs are still free text, and no validate check pairs drill options with substitutes (run today).

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch6.md)): still open.** Req 7.7's sentence grew on 2026-12-08 (#498); the clause this finding is about is unchanged.

**Status 2026-12-03 (main 7c6024e): still open.** Req 7.7 is unchanged at requirements.md:261. lint-workflow-policy.sh and triage-policy.sh have no commits in the range. No validate step checks that each drill has a substitute; only scripts/triage-policy.sh and its test read `drills`. Confidence: high.

**In short:** Req 7.7 says each manual-run ("dispatch") input is declared with its allowed values, and a drill's substitutes beside it. Two inputs, `image` (build) and `component` (e2e), are free text; they are checked at run time against the active set. The drill substitutes live in another section of the policy file, and nothing in validate checks that each drill option has a substitute; a missing one is refused only when someone dispatches it.

**Today (2026-12-03, main 7c6024e):**
- catalogue-policy.yaml:316-318 and :373-375: `type: string`. .github/workflows/build.yml:37-42 and e2e.yml:18-23 are the same.
- build.yml:94: a dispatched name not in the active set fails by name.
- catalogue-policy.yaml:331-333: the `drill` input, `options: [none, kev-outage, kev-synthetic]`, with the comment "the substitutes are triage.drills above". :235-237 hold `triage.drills`.
- scripts/triage-policy.sh:87-99: the only binding, at dispatch time (:95-96 refuses an undeclared drill).

**Who is affected:** Wording mostly: the values are declared and held at run time.

**Options:**
1. **Narrow Req 7.7, and check the drill pairs.** Req 7.7 admits a free-text input refused at run time against a declared list (the active set); validate gains a check that every drill option other than `none` has a `triage.drills` entry and the reverse. Cost: docs plus one test-first slice.
2. **Narrow Req 7.7 only.** Docs only; a missing substitute stays a dispatch-time refusal.
3. **Make the two inputs choices.** `options:` listing the active definitions and components. Cost: the workflow files must change with every activation, and the lint keeps them equal; more churn than the finding is worth.

**Decision:** [x] 1  [ ] 2  [ ] 3   Notes:

Decided 2026-12-21 (owner): option 1, docs and code. Req 7.7 admits a free-text dispatch input that a run refuses against a declared list, as build.yml:105-107 does for `image` and e2e.yml:66-68 for `component`. validate also checks that every drill option other than `none` has a `triage.drills` entry, and the reverse (Req 7.10). Plan: spec.md, "Plan 2.4, batch 6".

## F87: CONVENTIONS.md says the frontend compiles every definition on each PR build

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch5.md)): fixed by #568.**

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch5.md)): still open.** The sentence (docs/CONVENTIONS.md:377-379) is unchanged, and #531 gave build.yml's `detect` step one more reason to build a definition a pull request does not change: a changed smoke check under `smoke:` (build.yml:166-178).

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch5.md)): still open.** The sentence is unchanged.

**Status 2026-12-03 (main 7c6024e): still open.** The false sentence is unchanged. It sits at docs/CONVENTIONS.md:367-369, shifted by #469's F28 pass, which did not reword it (`git log -S` on the phrase finds no PR in the range). build.yml still builds only the definitions a pull request touches. Confidence: high. Not verified here: run build.yml.

**In short:** CONVENTIONS.md says the DHI frontend, the authoritative check of a definition, "compiles every definition on each PR build". A pull request builds only the definitions it changes (plus a few added for VEX, exception and gate changes); one that touches no definition compiles none.

**Today (2026-12-03, main 7c6024e):**
- docs/CONVENTIONS.md:367-369: "it compiles every definition on each PR build (Req 7.2, ...)". Line :369 now adds "Check: `.github/workflows/build.yml`."
- .github/workflows/build.yml:105-108: on a pull request, names come from changed `image/*/image.yaml`. :120-141 add the images that changed VEX statements name. :142-147 a change to build.yml adds one canary. :148-153 accepted-risk files add their image. :161-169 inactive ones drop out.
- docs/lanes.md:275 (was :257) and :355 (was :334) say it correctly. :290 now also says "builds only those".

**Who is affected:** A reader of the conventions.

**Options:**
1. **Docs only.** "it compiles each changed definition on the pull request that changes it". Cost: one sentence. Can ride with F28's CONVENTIONS.md pass (cluster 3.15).
2. **Leave it.**

**Decision:** [x] 1  [ ] 2   Notes:

Decided 2026-12-18 (owner): option 1, docs only, with the option's wording widened to what the code does. Cluster 3.15 merged as #469, so this goes in the documents pull request of batch 5. docs/CONVENTIONS.md:377-379 says what a pull request compiles: the definitions it changes (build.yml:120) and those it affects otherwise, the images named by changed VEX statements (:132-153), a canary on a change to build.yml (:154-159), the image of a changed accepted-risk file (:160-165) and, since #531, the definition whose smoke check changed (:166-178). Plan: spec.md, "Plan 2.4, batch 5".

## F88: The manual's line for the workflow-policy lint leaves out dispatch inputs

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch4.md)): fixed by #500 and #565.**

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch4.md)): partly fixed by #500 (00ca296, merged 2026-12-09).** The manual's row (docs/user-manual.md:3554) names the dispatch inputs, the top-level `env:` block, the runners and the variables that steer a tool. The validate step keeps its name "workflow schedule + permissions vs policy file (Req 7.10)" (validate.yml:179), quoted 14 times in five files (15 with triage/LOG.md:6300-6301, which breaks the name across two lines), and conductor/tracks/policy-runs-on_20261210/spec.md:88 records the choice to keep it.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch4.md)): still open.** The row and the step name are unchanged. Since 2026-12-03 the criterion itself was widened (#498). On c8c1290 (2026-12-10): #500 (00ca296, task 21.3) rewrote the manual's row for the workflow-policy lint, which names dispatch inputs now (docs/user-manual.md:3341), so it is partly fixed on c8c1290; the validate step's name is unchanged (validate.yml:134).

**Status 2026-12-03 (main 7c6024e): still open.** The manual row and the step name are unchanged. The lint still holds dispatch inputs. Its success message at scripts/lint-workflow-policy.sh:128 now names "dispatch input" too, but that is not a docs fix. Confidence: high

**In short:** The manual's scripts table says the workflow-policy lint holds "every workflow's cron and permissions" to the policy file. Since 2026-10-23 it also holds every manual-run input. The validate step's name says the same short thing.

**Today (2026-12-03, main 7c6024e):**
- docs/user-manual.md:2843 (was :1672): "Every workflow's cron and permissions equal the policy file's declarations, both directions (Req 7.10)".
- .github/workflows/validate.yml:107 (was :92): step name "workflow schedule + permissions vs policy file (Req 7.10)".
- scripts/lint-workflow-policy.sh:15-20 (header) and :76-99: dispatch inputs are held too. :128 is the success line naming them.
- The required check is the job name "yamllint, pin lint, policy tests" (validate.yml:13; .github/rulesets/main_sec.json:44), not the step name.

**Who is affected:** A reader of the manual.

**Options:**
1. **Docs only.** The table row says "cron, permissions and dispatch inputs". Cost: one cell.
2. **Docs and the step name.** As 1, and validate.yml:92's step name gains "+ dispatch inputs". Cost: one more line. Risk: none; the job name, not the step name, is the required check (main_sec.json:45).
3. **Leave it.**

**Decision:** [ ] 1  [x] 2  [ ] 3   Notes:

Decided 2026-12-18 (owner): option 2, with the step renamed too, so that its name says what it checks (the owner: "it needs to be congruent"). #500 had already fixed the manual's row. The step becomes "workflow settings vs policy file (Req 7.10)" (validate.yml:179) and its comment (:169-175) names what the lint holds; the eight quotations in docs/lanes.md and the manual follow. The old name stays in the historical records: triage/LOG.md, the specs of finished tracks, this sheet and its readings. This supersedes conductor/tracks/policy-runs-on_20261210/spec.md:88, which kept the name. Plan: spec.md, "Plan 2.4, batch 4".

## F89: A LOG citation can resolve to a heading inside a code block

**Status 2026-12-24: built in #590, option 1.** scripts/lint-log-anchors.sh and scripts/lint-live-evidence.sh pass over fenced lines. Drill as for F39, through a ledger row.

**Status 2026-12-24 (main 64aaa4b0): still open, decided.** Its example run again on a copy of main; it still passes or crashes as described.

**Status 2026-12-18 (main b68ecea3; [reading](./readings/lows-2026-12-18/batch7.md)): still open.** The resolver (scripts/lint-log-anchors.sh:67-80) still takes every `^#{1,6}\s` line as a heading, fence or not, and since #536 a third check reads the sections it cuts.

**Status 2026-12-08 (main f127ebf; [reading](./readings/lows-2026-12-08/batch7.md)): still open.**

**Status 2026-12-03 (main 7c6024e): still open.** The resolver still treats any `^#{1,6}\s` line as a heading, with no fence tracking. Repeated the probe at today's HEAD. A LOG with a fenced "## fake heading" gives `resolve` output "ok LOG.md#fake-heading". Since the sheet, more rests on this resolver: #463 added the F22 evidence-kind section reader (`section_text`, which also uses the same `marks`), and #470 added a `resolve` mode for lint-live-evidence.sh. Confidence: high

**In short:** Exceptions and VEX statements cite a heading in triage/LOG.md, and a lint checks that the heading exists. The lint takes every line starting with `#` as a heading, including lines inside a fenced code block, which GitHub does not render as headings. A citation to such a line would pass with no anchor behind it. LOG.md has no such line today.

**Today (2026-12-03, main 7c6024e):**
- scripts/lint-log-anchors.sh:61-74: every line matching `^(#{1,6})\s+` becomes a heading and a section mark. There is no fence tracking.
- scripts/lint-log-anchors.sh:77-83 (`section_text`, F22, #463) cuts sections at those same marks. :117-120 is the `resolve` mode (#470).
- scripts/lint-live-evidence.sh:60, :148-155: the ledger's LOG citations go through that resolver (F31, #470).
- triage/LOG.md has 7 fenced blocks (14 fence lines, :59 to :1237). None holds a `#` line.
- Probe repeated 2026-12-03 in scratch: a fenced heading resolves "ok".

**Who is affected:** Latent.

**Options:**
1. **Track fences in the resolver.** Lines inside ``` or ~~~ fences are not headings. Cost: one test-first slice. It would fit cluster 3.9 or 3.16, before F22 and F31 rely on the resolver more.
2. **Leave it.** No fenced heading-like line exists.

**Decision:** [x] 1  [ ] 2   Notes:

Decided 2026-12-24 (owner): option 1, code, in both readers, with Req 9.18 reworded. scripts/lint-log-anchors.sh and the second reader in scripts/lint-live-evidence.sh pass over lines inside a fenced code block, so a fenced line is neither a heading nor the end of a section. Plan: spec.md, "Plan 2.4, batch 7".

## F90: The documents say the smoke test runs the recipe verbatim and reports every step's exit code

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch1.md)): fixed by #474.** The closing pull request corrects where the exit code stands and one comment; comments and pass messages of scripts/consumer-smoke_test.sh still say "verbatim".

**Status 2026-12-03 (main 7c6024e): partly fixed by #453.** #453 (6a32991) removed both "every step's exit code" (user-manual.md:841-843 now says "each step's result (ok or failed)") and the added pipefail (consumer-smoke.sh:142 is a plain `bash -c`, and the recipe opens with `set -euo pipefail`). It also rewrote the lanes.md truth line. The "verbatim" claim remains in several places, while the script still splits the recipe into steps and substitutes REF. Confidence: high

**In short:** The daily smoke test runs the README's verify recipe against one published image. The documents say it runs the recipe "verbatim" and reports "every step's exit code". In fact it splits the recipe into steps, puts the real digest in place of `REF`, runs each step in its own shell with `pipefail` added, and records only "ok" or "failed"; the exit code appears only in a failed step's error line.

**Today (2026-12-03, main 7c6024e):**
- scripts/consumer-smoke.sh:97-118: the recipe is split into steps, and :105-106 replace `REF=`. :142 runs each step in its own `bash -c` with the recipe's prelude. :143 records only ok or failed. :146 puts the exit code in the error line only. :7 (header) still says "VERBATIM".
- The "verbatim" claim: docs/user-manual.md:332, :841, :1620, :2869; docs/CONVENTIONS.md:771; docs/live-evidence.md:90, :241 (the row title; its body now says "each step run as published", #462); Req 9.13 (.specs/dhc-catalogue-mvp/requirements.md:289).
- docs/lanes.md:1203 states the truth: "commands as published: each step in its own plain `bash -c` shell ... `REF` set to the smoke digest".
- **Example or citation since 2026-11-29:** The lanes.md "not word for word" line (old :1143) is gone. #453 replaced it with :1203.

**Who is affected:** A reader of the manual.

**Options:**
1. **Docs only, in cluster 3.2.** The places above say: the recipe's commands are run one step per shell against one supported digest (REF set to it), and the report gives each step's result, with the exit code of a failed step. Req 9.13's "verbatim" is read as "the published commands, unchanged". Cost: docs only, in the pull request that changes the smoke test anyway.
2. **Docs, plus record every exit code.** As 1, and the report records each step's exit code, not only ok or failed. Cost: one small slice.
3. **Run the recipe as one script.** No splitting: the whole recipe, with REF set, in one shell. Cost: one or two slices. Risk: the report loses per-step results, the thing the summary is built on.

**Decision:** [x] 1  [ ] 2  [ ] 3   Notes:

Decided 2026-12-04 (owner): option 1; done in this branch.

## F91: SECURITY.md says no digest has been revoked and no advisory published

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch1.md)): fixed by #474.**

**Status 2026-12-03 (main 7c6024e): still open.** SECURITY.md was edited by #453, #468 and #470, but neither sentence changed. The lines only moved. Confidence: high

**In short:** SECURITY.md says "No digest has been revoked" and that no advisory "has been published as of 2026-09-07". The revocation drill (task 16.12) revoked the drill image's digest on 2026-11-05, and its advisory was published on 2026-11-07. The advisory sentence is dated, so it was true for its date, but a reader takes it as current.

**Today (2026-12-03, main 7c6024e):**
- SECURITY.md:223: "None has been published as of 2026-09-07."; :235: "No digest has been revoked."
- triage/revocations.yaml:24-30: drill-app `sha256:cf147012...`, `withdrawal: delete-version`, advisory GHSA-mxcv-w9jx-vj6j, date 2026-11-05.
- docs/live-evidence.md:232 (9.4, advisory published 2026-11-07), :233 (9.5), :235 (9.7).
- **Example or citation since 2026-11-29:** The live-evidence citations moved from :221/:222/:224 to :232/:233/:235. The content is unchanged.

**Who is affected:** A consumer reading the trust statement.

**Options:**
1. **Docs only, in cluster 3.2.** :203 says one digest has been revoked, in a drill (with the record link), and :191 names the one advisory published (2026-11-07, a drill) or drops the date line and points to the advisories page. Cost: two sentences, in the pull request that already edits SECURITY.md.
2. **Docs only, in the documents cluster (3.17).**
3. **Leave it.**

**Decision:** [x] 1  [ ] 2  [ ] 3   Notes:

Decided 2026-12-04 (owner): option 1; done in this branch.

## F92: The terms memo's re-verification date has passed

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch1.md)): fixed by #474 and #478.**

**Status 2026-12-03 (main 7c6024e): still open.** There is no new memo, and the date is unchanged everywhere. #465 (review-by) and #456 (lint-time) did not add a check on register-row dates. Confidence: medium. Not verified here: trace every lint for a register-date rule. A grep of scripts for M6 or register dates found none.

**In short:** SECURITY.md's statement on the DHI redistribution terms rests on a memo whose sources were to be "re-verified by 2026-11-21". That date has passed with no new memo, and the register row and the todo item still show it open. This is a time-bound item in the review.

**Today (2026-12-03, main 7c6024e):**
- SECURITY.md:283-284: "Its sources are re-verified by 2026-11-21."
- docs/CONVENTIONS.md:805: register row M6, due 2026-11-21.
- tasks/todo.md:393: "2026-11-21: register row M6, re-verify the DHI terms memo." still listed.
- `ls data`: one terms memo, data/dhi-terms-2026-08-21.md.
- SECURITY.md changed in #453, #468 and #470 since the sheet. None touched the date.

**Who is affected:** A consumer relying on the terms statement.

**Options:**
1. **Re-verify (owner action).** The owner re-reads the memo's sources on the host (open-web research, per the repository's CLAUDE.md), drops a dated memo in data/, and the statement, M6 and the todo item get the new date. Cost: the owner's research time plus a docs pull request.
2. **Re-decide the date without re-verifying.** A new date with a recorded reason (for example "no Docker change seen"), the compat pattern. Cost: docs only. Risk: the statement rests on a three-month-old reading.
3. **Add a register-date check.** A lint fails validate when a register row's date has passed, like the compat date (Req 4.8). Cost: one or two slices; it would have caught this, and it changes nothing about the memo itself, so it comes on top of 1 or 2.

**Decision:** [x] 1  [ ] 2  [ ] 3   Notes:

Decided 2026-12-04 (owner): option 1; done in this branch. The re-verification is data/dhi-terms-2026-12-04.md, from GitHub sources read by the agent and the DSSA, Terms of Use and blog pasted by the owner (data/docker-terms-excerpts-2026-12-04.md). Every conclusion holds; the Terms of Use now carry the "not on a standalone basis" sentence too. SECURITY.md, register row M6 and tasks/todo.md carry the new date, 2027-03-04. Remaining gap: the DHI product page and FAQ were not re-read; they are named for the 2027-03-04 reading.

Option 3 added 2026-12-05 (owner): `scripts/lint-register-dates.sh` reads every "Review by" date of the register; validate fails on a passed one and the daily rescan lists passed and near ones in its summary. On its first run it failed on M5 (2026-10-22, 44 days passed), re-measured the same day (LOG 2026-12-05), and on M13's cell, rewritten to point at `chart/<name>/chart.yaml`. SECURITY.md now points at row M6 for the date instead of repeating it.

## F93: Decision 10 says the daily checks are all anonymous

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch1.md)): fixed by #474.** The same statement left in another place is corrected by the closing pull request.

**Status 2026-12-03 (main 7c6024e): still open.** Decision 10's sentence is unchanged, and rescan still logs in with no logout. New since the sheet: #459 added a third anonymous check, check-removed.sh (rescan.yml:530-541, via curl, which does not read docker's config). That leaves the logged-in checks as they were. Confidence: high. Not verified here: re-check check-visibility.sh beyond its header.

**In short:** Decision 10 says the new daily checks are "all anonymous reads or pulls, no new permissions", so they see what a consumer sees. The rescan job logs in to ghcr.io at the start and never logs out, so the smoke test, the portability scans and the revoked-tags listing run with the workflow's login. Only the governance and visibility checks read anonymously. That images can be pulled anonymously is asserted separately (Req 2.21).

**Today (2026-12-03, main 7c6024e):**
- .specs/dhc-catalogue-mvp/design.md:688-690: "four assertions (reporting enabled, ruleset drift, revoked tags, consumer smoke), all anonymous reads or pulls".
- .github/workflows/rescan.yml:138-143: `docker/login-action` to ghcr.io with GITHUB_TOKEN. There is no logout step.
- scripts/enumerate-catalogue.sh:71: `crane ls`, under that login.
- scripts/check-governance.sh:11: "Every read is anonymous, no token". :71-78 make a plain urllib request.
- .github/workflows/rescan.yml:530-541 and design.md:1454-1456: the removed-list check (F8, #459) reads anonymously.
- docs/lanes.md:1176 (was :1116): the job is logged in, "so its pulls and reads are not anonymous".
- conductor/tracks/requirements-check_20261122/kept-for-later.md:35: I1's reason "anonymous by design (Decision 10)".

**Who is affected:** A reader of the design; and the owner's reasoning in I1.

**Options:**
1. **Docs only.** Decision 10 says which checks read anonymously (governance, visibility) and which run under the workflow's read login (smoke test, portability, revoked tags), and that anonymous pullability is asserted by 2.21. I1's reason is re-read in that light. Cost: one paragraph.
2. **Make the consumer-facing reads anonymous.** The smoke test and the revoked-tags listing run with an empty Docker config, so they see exactly what a consumer sees. Cost: two slices. Risk: rate limits on anonymous pulls; none measured.
3. **Leave it.** lanes.md already tells the truth.

**Decision:** [x] 1  [ ] 2  [ ] 3   Notes:

Decided 2026-12-04 (owner): option 1; done in this branch.

## F94: The revocation schema does not require the tombstone digest

**Status 2026-12-24 (main cb8c83bb; [reading](./readings/lows-2026-12-24/batch1.md)): fixed by #474.**

**Status 2026-12-03 (main 7c6024e): still open.** No PR in b233a53..7c6024e touched triage/revocations.schema.yaml or triage/revocations.yaml. The tombstone field is still optional for every withdrawal kind. Confidence: high for the schema text. Not verified here: run yamale.

**In short:** A revoked digest can be withdrawn by deleting the version or by parking its tags on a "tombstone" (a placeholder image). The documents say a tombstone withdrawal records the tombstone's digest. The schema makes that field optional whatever the withdrawal kind, so an entry with `withdrawal: tombstone` and no digest passes. The tombstone move is not built yet, so no entry is exposed.

**Today (2026-12-03, main 7c6024e):**
- triage/revocations.schema.yaml:13-21: `withdrawn` with :18 `withdrawal: enum('delete-version', 'tombstone')` and :19 `tombstone: regex(..., required=False)`. :4 has the `replaced`/`withdrawn` split.
- triage/revocations.yaml:11-13: a tombstone withdrawal "names the manifest".
- docs/user-manual.md:2077-2087 (was :1111-1121): B2 records `tombstone:` the manifest digest. "Not built" is at :2082. :2087 says "the entry records its digest".
- The one entry (triage/revocations.yaml:24-30) is `delete-version`.
- Not verified here: repeat the review's yamale probe.

**Who is affected:** Latent.

**Options:**
1. **Split the schema.** Two includes, `withdrawn-delete` (no tombstone) and `withdrawn-tombstone` (tombstone required), the same shape as the `replaced`/`withdrawn` split at :4. Cost: one small slice with a fixture each way.
2. **Leave it until B2 is built.** The first tombstone definition (user-manual.md:1119-1121) is the natural moment to tighten the schema.

**Decision:** [x] 1  [ ] 2   Notes: Decided 2026-12-04 (owner): option 1 (the schema split now, tombstones not built); done in this branch (RED-111, GREEN-111). drill-app could not have been a tombstone: B2 was not built on 2026-11-05 and the drill's spec records why delete-version was used.
