# Implementation plan: The function read on every platform a statement speaks for

**Track ID:** arm64-function-read_20261224
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-24
**Status:** [~] phase 2 in progress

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

- [ ] **2.1** A drill run first: the tools the scripts call, listed on `ubuntu-24.04-arm`, kept as a reading
- [ ] **2.2 RED and GREEN:** which images a pull request's added statements name, a script with a suite: a version, no version, two definitions on one repository, another justification, a statement only the base has
- [ ] **2.3 RED and GREEN:** a tag resolved to its platform manifests, one line per manifest for the job's matrix; a tag the registry does not hold named, not failed (stub tools)
- [ ] **2.4 RED and GREEN:** the read of one manifest as a script: pulled by digest, exported, scanned, reported, counted (stub tools); an export that fails is red by name
- [ ] **2.5 RED and GREEN:** the job in `build.yml` and its evidence gate; its runner in `catalogue-policy.yaml`; the workflow lint and the pin lint green
- [ ] **2.6** Live: one drill commit that adds a statement naming grafana and cert-manager-webhook, taken out before the merge; every Go binary of their four manifests read; the control on grafana's arm64 server
- [ ] **2.7** The manual, the lane diagram, the design's passage as built; ledger row 6.73; the LOG entry
- [ ] **2.8** The pull request; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] Every suite green; `scripts/lint-workflow-policy.sh`, `scripts/lint-pins.sh` and `scripts/render-verification.sh --check .` as validate runs them; yamllint on the workflow and the policy file

## Phase 3: the triage rule held (task 27.4, one pull request)

Dependency: phase 2 merged; the owner's answer 2, or the draft.

### Tasks

- [ ] **3.1 RED and GREEN:** the anchor lint asks a statement of kind `govulncheck`, `function-table` or `callers`, dated from the rule's day, for one cited report per platform its definition declares
- [ ] **3.2 RED and GREEN:** a statement dated before that day is not asked; a structural one is not asked
- [ ] **3.3** `docs/CONVENTIONS.md`, the manual, `triage/README.md`; ledger row 6.74; task group 27 and the track's closing ticks
- [ ] **3.4** The pull request; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] `scripts/lint-log-anchors_test.sh` and `scripts/lint-log-anchors.sh statements .` green; `scripts/lint-conventions.sh` green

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
