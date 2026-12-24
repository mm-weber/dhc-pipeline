# Implementation plan: The function read on every platform a statement speaks for

**Track ID:** arm64-function-read_20261224
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-24
**Status:** [x] complete with the merge of #593, the last phase (2026-12-24); phase 0 #587, phase 1 #589 (fa15df2b), phase 2 #591 (cb8c83bb)

## Overview

Four phases, four pull requests. Phase 0 is this pull request: the track, Req 6.73 and 6.74 and task group 27; the owner confirms by merging and answers the open questions by review, or leaves them as drafted. Phases 1 to 3 are built test first: the orchestrator dispatches a RED agent for one failing case and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md). Each phase branches from main once the phase before it is merged.

## Phase 0: the track and the criteria (this pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`
- [x] **0.2** Req 6.73 and 6.74 with their amendment note; the design's passage and two error-handling rows; ledger rows 6.73 and 6.74; task group 27 and its coverage
- [x] **0.3** The pull request; the owner merges (checkpoint): #587, merged 2026-12-24 as 1e3a88e1 with no review comment, so the four drafted answers stand

## Phase 1: the restore step reads arm64 (task 27.2, one pull request)

Dependency: phase 0 merged. Written for the drafted answers.

### Tasks

- [x] **1.1 RED and GREEN:** one arm64 program of the suite's own Go release, stripped and unstripped, read at the address its symbol table names (5991088b the table's key, nothing read differently; 3cd56156 go1.27 for arm64, offset 344 in `.gopclntab`)
- [x] **1.2 RED and GREEN:** the table keyed by Go release and processor; one case per pair, go1.20 to go1.27, linux/amd64 and linux/arm64; a pair that does not prove left out and logged below (126514a9: all seven older arm64 pairs proved, none left out)
- [x] **1.3 RED and GREEN:** a position-independent arm64 build of go1.27; an arm64 build with a Go experiment (5a7306d2: the position-independent case; the experiment case not built, see the deviations)
- [x] **1.4 RED and GREEN:** a third processor refused by name with its release (386, riscv64); the refusal says which pairs the command reads (in 3cd56156; the refusal names the binary's own pair, see the deviations)
- [x] **1.5** ADR 0007's amendment; the command's doc comment, `triage/README.md` and the manual where they say amd64 only (the doc comment in 3cd56156; the README and the manual say it nowhere about this command, so they stay; the stub refusals of `scripts/go-function-scan_test.sh` and `scripts/go-function-report_test.sh` follow the command's new line)
- [x] **1.6** The pull request; the owner merges (checkpoint): #589, merged 2026-12-24 as fa15df2b with no review comment

### Verification (orchestrator)

- [x] `go test ./...`, `go vet` and `gofmt` in `triage/rescan`, after every slice; `scripts/go-function-scan_test.sh` (18) and `scripts/go-function-report_test.sh` (22); the lints as validate runs them

## Phase 2: the read of the published platform manifests (task 27.3, one pull request)

Dependency: phase 1 merged; the owner's answers 1, 3 and 4, or the drafts.

### Tasks

- [x] **2.1** A drill run first: the tools the scripts call, listed on `ubuntu-24.04-arm`, kept as a reading (not first, see the deviations: the tools are a notice of run 51621389472; LOG 2026-12-24)
- [x] **2.2 RED and GREEN:** which images a pull request's added statements name, a script with a suite: a version, no version, two definitions on one repository, another justification, a statement only the base has (`scripts/statement-images.sh`, six cases: df357638, ca5fb113, d77d359b, 2c47d9e2, 4dbd1597, c5cca3dc; the append lint writes its new claims to a file, so that added has one definition: cf8564e7, 208c2d20)
- [x] **2.3 RED and GREEN:** a tag resolved to its platform manifests, one line per manifest for the job's matrix; a tag the registry does not hold named, not failed (stub tools) (`scripts/image-manifests.sh`, eight cases: 6c6c81ee, df2cb9df, 36239d98, dccb155e, b08feea8, 6b901da2, e2ea4e0e, 5b955516)
- [x] **2.4 RED and GREEN:** the read of one manifest as a script: pulled by digest, exported, scanned, reported, counted (stub tools); an export that fails is red by name (`scripts/go-function-published.sh`, fourteen cases: ffd0e030, db2fb228, 21d580d6, af979e54, 889ef057, eef879f4, 2cfdbb06, 4e4ba5b5, 0e77d7e4, f58a9d38, e600ff79, 6ff5aa5b, 57af2ceb, d34bb37c)
- [x] **2.5 RED and GREEN:** the job in `build.yml` and its evidence gate; its runner in `catalogue-policy.yaml`; the workflow lint and the pin lint green (ed0b52e0: three jobs, the gate, the policy entry, validate's three suite steps, the Renovate fixture test; 0d7d65da: the pin linter's suite; eb7c51b5: the step condition #590 brought; no gate step, see the deviations)
- [x] **2.6** Live: one drill commit that adds a statement naming grafana and cert-manager-webhook, taken out before the merge; every Go binary of their four manifests read; the control on grafana's arm64 server (two drill commits, 149b0929 and 16a4ab4e, pushed and run before the rebase as 789001ea and 711a4810, taken out in 0cb7d819; runs 51615086375 and 51621389472; the control 394,385 functions both ways; LOG 2026-12-24)
- [x] **2.7** The manual, the lane diagram, the design's passage as built; ledger row 6.73; the LOG entry (e5ce76f8: the manual and the lane document; 27214fc3: the design, the ledger, the LOG entry, the task, this track's spec)
- [x] **2.8** The pull request; the owner merges (checkpoint): #591, merged 2026-12-24 as cb8c83bb with no review comment

### Verification (orchestrator)

- [x] Every suite green; `scripts/lint-workflow-policy.sh`, `scripts/lint-pins.sh` and `scripts/render-verification.sh --check .` as validate runs them; yamllint on the workflow and the policy file (run by the orchestrator on 0cb7d819, the tree this line was written on, the drill out and #590 under it. 89 of the 90 suites under `scripts/` exit 0, among them the three new ones with 6, 8 and 14 cases, `scripts/lint-vex-append_test.sh` and `scripts/lint-pins_test.sh`. The ninetieth, `scripts/provenance-real_test.sh`, did not start: it asks for cosign 2.6.5 on PATH, the devcontainer has another, and validate runs it with the pinned tools. The three lints named here exit 0, and so do `scripts/lint-validate-steps.sh`, `scripts/lint-release-steps.sh`, `scripts/lint-log-anchors.sh statements`, `scripts/lint-live-evidence.sh`, `scripts/lint-conventions.sh`, lychee offline and the Renovate fixture test; yamllint reports no error. `scripts/statement-images.sh` against main lists nothing, so the two reads are handed nothing)

## Phase 3: the triage rule held (task 27.4, one pull request)

Dependency: phase 2 merged; the owner's answer 2, or the draft.

### Tasks

- [x] **3.1 RED and GREEN:** the anchor lint asks a statement of kind `govulncheck`, `function-table` or `callers`, dated from the rule's day, for one cited report per platform its definition declares (6c06704b the report per platform; 6661746a the run on the heading's line; 7d424b5b a product without a version; b84d979a a product no definition publishes; a0b33a98 a later entry beside the statement's id; the pinning cases f59e99a6 and 84187b9e)
- [x] **3.2 RED and GREEN:** a statement dated before that day is not asked; a structural one is not asked (331b18d3 the rule's day; a6658c96 structural)
- [x] **3.3** `docs/CONVENTIONS.md`, the manual, `triage/README.md`; ledger row 6.74; task group 27 and the track's closing ticks (d8b68ee1 the texts, the design's passage, the ledger row, the log entry and the task ticks; the closing ticks in the commit after it)
- [x] **3.4** The pull request: #593; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] `scripts/lint-log-anchors_test.sh` and `scripts/lint-log-anchors.sh statements .` green; `scripts/lint-conventions.sh` green (the whole chain on 5bcf85a7, every suite and the lints as validate runs them: 107 checks, 106 of them exit 0. The suite holds 63 cases, the lint on the tree prints `16 statement citation(s) resolve to LOG.md headings`, and the conventions lint counts 75 rules, each marked. The one other exit is `provenance-real_test`, which asks for cosign 2.6.5 and finds 3.x in the devcontainer. The lint was also rehearsed on a copy of the tree with one made-up statement: four reports named, then one, then none)

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-24 | 0.2 | Two criteria, 6.73 and 6.74, where the proposal of 2026-12-23 drafted three, 6.72 to 6.74 | 6.72 was taken on 2026-12-23 (#585). The proposal's first promised a read "with or without a symbol table", which every new Go release breaks by design (ADR 0007, consequences); its second repeated the last clause of 6.13 and 6.16 | 6.73 is the read with its own event, 6.74 the citation, widened to the call-site basis; the rule per Go release and processor goes to ADR 0007 in phase 1 |
| 2026-12-24 | 1.1 | A step before the first failing test: the table re-keyed by Go release and processor with nothing read differently (5991088b) | A failing test that names a key the table does not have would fail at compiling, not at the command, and would not show the refusal it is about | One agent, the suite green before and after; the table's own test changed only in how it reads the key |
| 2026-12-24 | 1.2 | Seven pairs in one red phase | One behaviour, an arm64 build of a release the command reads for amd64, on seven releases | Each pair seen failing by itself, after its program was built and its address named; each entry measured on its own build |
| 2026-12-24 | 1.3 | The position-independent arm64 case passed at once, and no code changed for it | The module record of such a build holds the addresses in the file, as on amd64 | Seen failing with the entry for go1.27 and arm64 taken out of the table, then put back byte for byte |
| 2026-12-24 | 1.3 | No arm64 build with a Go experiment | The experiment is cut from the release text before the pair is looked up, so an arm64 case would prove nothing the two amd64 cases do not | Not built |
| 2026-12-24 | 1.4 | No slice of its own, and the refusal lists no pairs | riscv64 took arm64's place in the test of a refused processor in 1.1's red phase, as a guard that passes before and after. A list of pairs in the refusal would repeat the table | One refusal for a missing pair: it names the binary's processor and, as every refusal, its release |
| 2026-12-24 | 0 | No measurement of the agent's own in this phase | The local run, one program per Go release built for arm64 against a scratch copy of the restore step, needed an approval that did not come | Phase 1's first slices are that measurement, kept in the suite |
| 2026-12-24 | 2.1 | The tools of the arm64 runner were read last, not first | The scripts were built against stand-in tools, and the first live run was itself the reading of the real ones | A notice of run 51621389472: Ubuntu 24.04.5, GNU Binutils 2.42, Docker 28.0.4, jq 1.7, GNU tar 1.35, go1.27.5 after the job's setup |
| 2026-12-24 | 2.2 | Added is what `scripts/lint-vex-append.sh` counts as new, and the lint gained a report for it (two cycles) | A second reading of the base against the head could disagree with the lint that guards the same change | `LINT_VEX_APPEND_NEW` names a file that gets the new claims; a change the lint refuses is not read, by name |
| 2026-12-24 | 2.2 to 2.4 | Thirty cycles where the plan names about ten cases | One behaviour per failing case; the plan did not name a product that names no image, a refused change, the registry's second answer (`DENIED`), a third platform, an index naming no image, the install's retries, an early end without a name, the Go release whole | All in the four suites; a case that passed at once was seen failing against an altered copy of its script |
| 2026-12-24 | 2.4, 2.5 | No evidence gate step in the read jobs (the spec's FR-4, first box) | The build's step is `continue-on-error` and needs a gate behind it. The read's step is not, so each failure can end the script with its own line | `scripts/go-function-published.sh` names the manifest on every red end, a guard on exit included; the build gate judges the jobs' results |
| 2026-12-24 | 2.4 | The build's own step does not call the new script | It reads an image the leg built, under `continue-on-error` with its gate; moving it would change Req 6.13's path, which this task leaves as it is | Left, and named to the owner in the pull request; the two share `scripts/go-function-scan.sh` and `scripts/go-function-report.sh` |
| 2026-12-24 | 2.5 | Two read jobs, one per processor, and Go set up with `actions/setup-go` (the spec's FR-3 said no tool beyond the build job's) | `scripts/lint-workflow-policy.sh` holds a job's runner to a declared value, so one matrix cannot carry two runners. The build's step uses the Go its runner image carries, which the repository neither names nor checks; a second runner image would make that two | The read jobs take `rescan.yml`'s way, the same pinned action and the `go.mod` toolchain, held by `scripts/lint-pins.sh` |
| 2026-12-24 | 2.5 | No failing test written for the wiring | Workflow files are configuration; their tests are the lints and the suites that read the real files | Seen red on the way and fixed: the Renovate fixture test (three govulncheck pins at one version), the pin linter's setup-go rule and its suite's count of Go jobs, and #590's step condition |
| 2026-12-24 | 2.6 | Two drill commits, the second naming cert-manager-webhook alone | The red path is in the criterion and was not in the plan's 2.6. grafana's own build is red today at the scan gate (17 uncovered HIGH findings this change does not touch), and the build gate stops at a red build before it comes to the read | Run 51621389472: the arm64 leg red by name, the amd64 leg green, the gate red with `function-read-arm64: failure` |
| 2026-12-24 | 2 | The branch was rebased once in the phase | #590 merged while the pull request was open and changed files this phase touches | 36 commits replayed, one conflict in the manual's script table (both rows kept); the hashes in the tasks above are the rebased ones |
| 2026-12-24 | 3.1, 3.2 | Eight cycles and twelve pinning cases where the plan names two tasks | One behaviour per failing case. The plan did not name the run on the heading's line, a product without a version, a product no definition publishes, or a report read later | Cases 10a to 10s of `scripts/lint-log-anchors_test.sh`; 10a to 10f and 10r seen failing first |
| 2026-12-24 | 3.1 | The twelve pinning cases went to the RED agent in two dispatches, eleven and one, written one at a time | Each passed at once and no production change followed it, so no red phase held several tests | Each case was seen failing against its own copy of the lint with one line altered; two cases needed a copy per half |
| 2026-12-24 | 3.1 | A report also counts on any line of the log that names the statement's id or an alias it carries (the spec's FR-5 said "in a section it cites") | A published statement and a written entry are not edited. On the day a definition gains a platform, a measured statement would be asked for a report its cited section cannot gain, and nothing the author may do would turn the lint green | Cycle 8 (a0b33a98), the way out the evidence kind already has; the spec's paragraph amended |
| 2026-12-24 | 3.2 | Only a statement's own timestamp counts, and one that is absent or cannot be read is asked | The compiler discards the document's timestamp, and `scripts/lint-vex-append.sh` and `scripts/lint-vex-product.sh` read it the same way. A fallback to the document's would exempt a new statement written into an old document | Case 10o pins both halves; case 10p pins that the day is read in UTC from the parsed timestamp |
| 2026-12-24 | 3.1 | The lint's Python asks `scripts/definition-lib.sh` through a shell, and reads a definition's `platforms:` itself | The image's name is known only once a statement is read, and an exported shell function is steering under `scripts/lint-workflow-policy.sh` (Req 7.10). The library has no reader of platforms | `definitions_publishing` stays the one place that maps a name to its definitions; the library's header names the lint as a reader |
| 2026-12-24 | 3.3 | No live reading of the rule, and no drill statement in this pull request | The plan names none for this phase, and no statement of a measured kind has been recorded since the rule's day | Rehearsed on a copy of the tree with one made-up statement (four reports named, then one, then none); ledger row 6.74 stays unexercised until the first such statement |
| 2026-12-24 | 3.4 | The pull request was opened before the documents were written | The ledger row, the task line and the log entry cite its number | #593 opened on the code alone, its text replaced when the documents were in |
| 2026-12-24 | 3.3 | A live reading after the track's close, on a drill pull request of its own | The owner's word after the merge of #593, to go on with the track; the row of 3.3 above says why #593 carried none | #595, closed without a merge: validate run 51674403733 red with three reports named, validate run 51676349877 green once both were cited; ledger row 6.74 exercised, LOG 2026-12-24 |
