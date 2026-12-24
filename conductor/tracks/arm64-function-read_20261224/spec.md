# Track specification: The function read on every platform a statement speaks for

## Overview

**Track ID:** arm64-function-read_20261224
**Type:** feature
**Priority:** medium (no clock: no statement on an absence or a call-site basis names a current tag today)
**Created:** 2026-12-24
**Author:** the owner, drafted by the agent
**Spec source:** ADR 0007, "Not decided here" ("arm64 binaries") and its amendment of 2026-12-14, point 4; the council of 2026-12-23 on the proposal to read stripped arm64 binaries; the owner's choice of 2026-12-24, option B (the pull request that adds a statement reads the published images it names); `.specs/dhc-catalogue-mvp/tasks.md` task group 27

### Description

A statement that says "not affected, the vulnerable code is never run" is attached to its image's index and to every platform manifest under it (Req 6.29). Every definition publishes two platforms, linux/amd64 and linux/arm64. The report such a statement rests on (Req 6.13) is made on a pull request's build, and that build is linux/amd64 alone. No step reads which functions an arm64 binary holds, so an absence shown on amd64 stands for arm64 unread.

**Why that is a gap.** Which functions a binary holds can differ by processor: a file built for one processor only (a name ending in `_amd64.go`, or a `//go:build` line), an assembly routine on one processor and its Go fallback on the other, another inlining decision. The report of 6.13 exists to put a reading in the place of such reasoning.

**What stands in the way,** read on 2026-12-24 on main 845857da:

| Part | Today | Where |
| --- | --- | --- |
| When functions are read | On a pull request alone, on the linux/amd64 image its build loaded | `build.yml`, step "govulncheck reachability (Req 6.13)" and the build's `platforms:` line |
| A stripped arm64 binary | Refused by name: "a binary for EM_AARCH64; this command reads EM_X86_64 only" | `triage/rescan/cmd/gofunc-address/main.go`; ADR 0007, amendment of 2026-12-14, point 4 |
| Giving the symbol back | `objcopy`, the runner's own, built for x86-64: it opens no arm64 file | `scripts/go-function-scan.sh`; binutils 2.42 on the runner image, and 2.40 in the devcontainer lists no aarch64 target |
| A refusal against a failure | A refusal by `gofunc-address` counts as `refused`, a failing `objcopy` as `broken` | `scripts/go-function-scan.sh` |
| The statement's citation | One evidence kind per statement, no platform | `scripts/lint-log-anchors.sh` (F22) |

So the two tool changes belong together: with the refusal gone and `objcopy` as it is, a stripped arm64 binary would end as a broken step where today it is a clean refusal.

**What the proposal's reading of 2026-12-23 showed.** It was made in a scratch copy and is not kept; phase 1 repeats it in the suite and phase 2 live. With the processor check taken out, `gofunc-address` printed the right address for grafana's arm64 server (go1.26), and that binary, stripped and given its symbol back, gave govulncheck the same 393,260 functions as unstripped. Two limits: `objcopy` opened the file only after its header was marked amd64 for the call, and the binary was stripped by the reader. ADR 0007 had the first half on record already: the review of its phase 2 found the right address on six further 64-bit processors, and the suite holds nothing for them (amendment of 2026-12-14, point 4). Grafana's two plugins come stripped from upstream and have no unstripped twin, so for them the suite's built programs are the proof.

**No statement waits for this.** Of the six statements with this justification, four name `13.1.7-alpine3.23`, which is no current tag; CVE-2026-84445's is followed by an under-investigation claim since 2026-12-15; CVE-2026-42151 rests on the structural basis. The first statement the rule applies to is the next one written.

### What changes for whom

- **The maintainer who writes a statement:** the pull request that adds a statement with this justification also reads the published images that statement names, each platform manifest from its own image, and shows one report per manifest. An absence or call-site claim cites each of them.
- **A pull request that raises a version:** nothing. Its own build is read as today.
- **A binary nobody can read:** red by name in the statement's pull request, never on main.

### The design, as drafted

1. **The restore step knows pairs.** Its table is keyed by Go release and processor. A pair is read only where the suite builds a program for it and finds, in the stripped build, the address the unstripped build's symbol table names. Go builds an arm64 program on an amd64 machine, so the suite needs no arm64 runner.
2. **Which images a statement names.** A product's version is a tag of its repository; a product without a version names every release tag of each definition that publishes to its repository. Each tag is resolved to its platform manifests as `scripts/enumerate-catalogue.sh` does, and each manifest is pulled by its own digest.
3. **Each manifest is read where its tools are at home** (open question 1): a job on a runner of the manifest's processor. `objcopy` is then the runner's own, and nothing is installed.
4. **The same two scripts, the same gate.** `scripts/go-function-scan.sh` and `scripts/go-function-report.sh` read the exported filesystem; a refused or broken binary fails the job by name.
5. **The citation is held by the anchor lint.** One cited report per platform for an absence or call-site claim.

## Functional requirements (EARS)

### FR-1: The address on arm64, proved pair by pair (Req 6.13, 6.16)

WHEN that restore step reads a stripped Go binary THE Scan Pipeline SHALL read it only for a pair of Go release and processor whose address its own suite proves on a program built in that suite, and SHALL refuse every other pair naming that binary's Go release and processor.

**Acceptance criteria:**

- [x] One case per pair in the suite, go1.20 to go1.27 for linux/amd64 and linux/arm64: the address found in the stripped build equals the one the unstripped build's symbol table names; each arm64 case seen failing first
- [x] A position-independent arm64 build of go1.27 is a case of its own, as it is for amd64 (it passed at once; seen failing with its entry taken out of the table)
- [x] A binary for a third processor (386, riscv64) is refused by name, with its release; a pair missing from the table is refused the same way, in one line that names the processor
- [x] A pair whose case cannot be made green stays out of the table and is named in the plan's deviations log (none arose: all sixteen pairs are read)
- [x] ADR 0007 gains a dated amendment: the table's key, the section each arm64 release keeps the address in, and what the suite does not show

### FR-2: The published images a statement names, read per platform manifest (Req 6.73)

WHEN a pull request adds a VEX source statement recording not_affected with justification vulnerable_code_not_in_execute_path THE Scan Pipeline SHALL report as Req 6.13 asks for every platform manifest of each published image that statement's products name, each read from that manifest's own image.

**Acceptance criteria:**

- [x] A script with a suite lists each `repository:tag` a pull request's added statements name: a version is that tag; no version is every release tag of each definition publishing to that repository; a statement with another justification or status names none; each case seen failing first (`scripts/statement-images.sh`, six cases; added is what `scripts/lint-vex-append.sh` counts as new, which it now also writes to a file; the case of another status or justification passed at once and was seen failing against two altered copies)
- [x] Each tag is resolved to its platform manifests, and each manifest is pulled by its own digest, never by a tag with a platform flag (`scripts/image-manifests.sh`, eight cases; `scripts/go-function-published.sh` pulls `<repository>@<digest>`)
- [x] The report is the one `scripts/go-function-report.sh` writes, under a heading that names the tag, the platform and the manifest's digest, in the run's summary and as one notice per binary (the heading names every tag that serves the manifest, joined by commas)
- [x] The pull request's own build is read as today (Req 6.13 unchanged) (the build's step is untouched and does not call the new script, see the plan's deviations)

### FR-3: Each manifest read on a runner of its processor (Req 6.73, 7.5, 7.10; open question 1)

THE Scan Pipeline SHALL read each such manifest in a job on a runner of that manifest's processor, with that runner's own objcopy, and SHALL install no tool for it that Req 7.5 asks a pin for beyond those its build job installs today.

**Acceptance criteria:**

- [x] The job runs on `ubuntu-latest` for linux/amd64 and on `ubuntu-24.04-arm` for linux/arm64, the second declared under `workflows` in `catalogue-policy.yaml` and held by `scripts/lint-workflow-policy.sh` (two jobs, one per processor, since the lint holds a job's runner to a declared value; run 51615086375 ran the arm64 legs on `ubuntu-24.04-arm`)
- [x] `scripts/go-function-scan.sh` calls `objcopy` as today: no cross tool, no edit of a file's header (the script is unchanged; GNU Binutils 2.42 on the arm64 runner)
- [x] The job holds read permissions only: it publishes nothing and writes to no branch (the workflow's `contents: read`, no block of the jobs' own; the images are pulled without a login)

### FR-4: What cannot be read is named, and a binary that cannot be read is red (Req 6.73, 6.16)

IF a Go binary in such a manifest, or such a manifest itself, cannot be read as Req 6.13 asks THEN THE Scan Pipeline SHALL fail that pull request naming that manifest and, for a binary, that binary, its Go release and its processor. IF no image is published under a tag such a statement names THEN THE Scan Pipeline SHALL report that tag as not measured, naming it, and SHALL fail nothing for it.

**Acceptance criteria:**

- [x] The job's evidence gate reads what the build's gate reads (installed, built, exported, listed, broken, refused, reported), each failing by name (built without a gate step, see the plan's deviations: the read's step is not `continue-on-error`, so each of these ends the script with its own line naming the manifest; fourteen cases in `scripts/go-function-published_test.sh`)
- [x] A manifest that cannot be pulled or exported is red by name: a partial filesystem would read as measured (finding F21)
- [x] A tag the registry does not hold is one notice and one line of the summary, and the job is green (the registry's two answers, `MANIFEST_UNKNOWN` and `DENIED`; not seen live)

### FR-5: The claim cites a report per platform manifest (Req 6.74, 6.15)

WHERE a triage decision records not_affected with justification vulnerable_code_not_in_execute_path on an absence basis or a call-site basis THE Triage Process SHALL cite in triage/LOG.md a report under Req 6.73 for every platform manifest of each published image that statement's products name, and SHALL NOT record that decision for a product no image is published for.

**Acceptance criteria:**

**What counts as a cited report (set at the start of phase 3, 2026-12-24).** A line, in a section the statement cites, that names the run and holds the report's heading as the read of the published image prints it: `run <id>` and `Go functions: <repository>:<tags> (<platform>, <digest>)`. The lint asks for one such line per product of the statement and per platform that the definitions publishing that product's repository declare. The repository is the product's own, the digest is a sha256 digest, and where the product carries a version the tags hold it. A product without a version is asked per platform alone, since the tags of its definitions move with every release and a recorded statement does not. The rule's day is 2026-12-24: a statement whose own timestamp is of that day or later, read in UTC, is asked, and so is one whose own timestamp is absent or cannot be read (the document's never counts). Amended while building (2026-12-24, plan deviation of 3.1): the line also counts anywhere in the log when it names the statement's id or an alias the statement carries, because neither a published statement nor a written entry is edited and a definition may gain a platform later. A product no definition publishes for a platform is refused by name. Whether the report shows what the claim says stays with the reviewer (out of scope below).

- [x] `scripts/lint-log-anchors.sh` asks a statement of evidence kind `govulncheck`, `function-table` or `callers`, dated from the rule's day, for one cited report per platform its definition declares, in a section it cites; a missing platform is named with the statement; seen failing first (cases 10a, 10d, 10e, 10f and 10r; 10g to 10q and 10s pin what already held, each seen failing against an altered copy of the lint)
- [x] A statement dated before that day is not asked: it is kept as recorded (Req 6.22), and none names a current tag. A structural one is not asked (cases 10b and 10c, each seen failing first; the six statements in the tree are not asked)
- [x] `docs/CONVENTIONS.md`, the manual and `triage/README.md` say the rule

### FR-6: Seen live and recorded (Req 7.11)

THE Repository SHALL record this change's first live readings in its ledger and LOG.

**Acceptance criteria:**

- [x] Phase 2's pull request carries one drill commit that adds such a statement and is taken out before the merge: its run reads both platform manifests of grafana and of one cert-manager image, every Go binary read, none refused (run 51615086375 on #591; a second drill commit showed the red path on cert-manager-webhook, run 51621389472)
- [x] The control, in that run: grafana's arm64 server, which keeps its symbol table, read as shipped and again stripped and given its symbol back; the two function lists are equal (394,385 functions both ways)
- [x] Ledger rows 6.73 and 6.74; one LOG entry (6.73 exercised with #591; 6.74 says what #593 built and stays unexercised until the first such statement, the rule rehearsed on a copy of the tree; LOG 2026-12-24, task 27.4)

## Scope

### In scope

- The restore step's table and suite; the read of published platform manifests in a pull request that adds such a statement; its job, runner and gate; the anchor lint's rule; Req 6.73 and 6.74, ADR 0007's amendment, the texts and the ledger

### Out of scope

- **A read at every release, or in the daily rescan:** not taken (the owner's choice of 2026-12-24). A report made at release has no row for an advisory published later, and the rescan would export every platform image every day.
- **Building the other platforms in a pull request** (open question 2, option B).
- **A machine comparison of a statement with its reports** (ADR 0007, decision 3): the lint holds that a report is cited per platform, the reviewer that it shows what the claim says.
- **Processors other than amd64 and arm64:** the policy file admits these two; a third arrives as a refusal by name.
- **A call-site read on a stripped binary** (`go tool objdump`): ADR 0007, "Not decided here", unchanged.
- **Req 6.13 to 6.16, 6.29 and 6.69:** their texts stay as they are.

## Dependencies

- Task group 23 (#511 to #538), merged: the restore step, the scan and report scripts, the evidence gate, the anchor lint's evidence kinds.
- GitHub's hosted runner `ubuntu-24.04-arm` (open question 1): listed in the README of actions/runner-images on 2026-12-24; this repository is public.

## Risks

| Risk | Answer |
| --- | --- |
| An arm64 build of an older Go release keeps the address in another section, or at another offset | Each pair is a case built in the suite; a pair that does not prove stays out of the table and is refused by name |
| The arm64 runner queues, or is withdrawn | The job waits or is red by name; a pull request publishes nothing. Option B of question 1 is the way back |
| The arm64 runner image lacks a tool the scripts call | Phase 2 starts with a drill run that lists them; the job calls only what both images carry |
| A statement's pull request is held up by a binary its claim does not concern | The gate names the binary. It is the binary that holds up that image's next build as well, once its pair is missing from the table |
| grafana's manifests are about 1.1 GB each | One manifest per job, the export removed before the report is written, as the build's step does since its first run left 94 MB free |
| The plugins have no unstripped twin to compare with | Their address passes the checks it passes on amd64 (one module record, the section its release uses); the control is the server |

## Open questions (the owner's calls)

1. **Where is an arm64 binary given its symbol back?**
   - **A, in a job on an arm64 runner (drafted):** `ubuntu-24.04-arm`, GitHub's hosted runner. The runner's own `objcopy`, Go and Docker, nothing installed, one entry in the policy file. It is this repository's first job on that runner.
   - **B, on the amd64 runner with Ubuntu's cross binutils** (`binutils-aarch64-linux-gnu`, the council's first idea): no workflow installs a package today, and Req 7.5 asks an exact version and a recorded checksum. That means the package fetched as a file, unpacked beside its libraries, and a pin Renovate does not follow.
   - **C, on the amd64 runner under emulation:** an arm64 image that holds binutils, pinned by digest, started for each `objcopy` call under the binfmt the build job registers. Some hundred megabytes pulled per job for one tool.
   - Not offered: marking the file's header as amd64 for the call, the proposal's workaround. It holds only while an x86-64 `objcopy` does nothing processor-specific to such a file, and nothing would say so on the day it does.
2. **A statement at a tag that is not published yet.** A pull request that raises a version may carry a claim over (Req 6.22), and `scripts/lint-vex-append.sh` (A4) admits a tag the head's definition declares.
   - **A, not on an absence or a call-site basis (drafted):** nothing is published to read, so the report says not measured and such a claim is not recorded. The finding is decided by a time-boxed exception in that pull request, and by a statement once the version is published. It costs a second pull request; no statement of this kind names a current tag today.
   - **B, that pull request builds the other platforms and reads its builds:** no wait. An arm64 build in such a pull request, and a second path beside the read of published images.
   - **C, recorded on the amd64 build alone, the other platforms cited within a set number of days:** no second pull request. For those days a signed statement speaks for a binary nobody read.
3. **Which added statements start the read?**
   - **A, those with this justification (drafted):** the only ones Req 6.74 asks a report for. A `fixed` statement is not held up by a binary it says nothing about.
   - **B, every added statement:** the rule `build.yml` already selects builds by. Every statement's reviewer sees the tables; more jobs per pull request.
4. **Is the published linux/amd64 manifest read too?**
   - **A, yes, every platform manifest (drafted):** the statement is attached to each, and the pull request's own build is another build of the definition. One more job per image.
   - **B, only the platforms the pull request does not build:** one job fewer; amd64's evidence stays a rebuild.

## References

- `docs/decisions/0007-go-function-presence.md`; `data/go-function-presence-2026-12-11.md`; the track go-function-presence_20261210
- `triage/rescan/cmd/gofunc-address/` (`gofuncPlaces`, `TestGofuncAddress_PrintsTheRightAddressForEveryPairItKnows`, `TestGofuncAddress_RefusesABinaryForAnotherProcessor`); `scripts/go-function-scan.sh`, `scripts/go-function-report.sh`, `scripts/go-candidates.sh`
- `.github/workflows/build.yml`: the job `changes` (which definitions a statement's change selects), the steps "govulncheck reachability (Req 6.13)" and "govulncheck evidence gate (Req 6.13)"
- `scripts/enumerate-catalogue.sh` (a tag's platform manifests), `scripts/definition-lib.sh` (`definitions_publishing`, `published_tags`), `scripts/lint-vex-append.sh` (A4), `scripts/lint-log-anchors.sh` (F22, F66, F67), `scripts/lint-workflow-policy.sh` (a job's runner)
- `triage/LOG.md`, "The six statements, read with the step"
