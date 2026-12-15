# Implementation plan: Which vulnerable functions each Go binary contains, read from the binary itself

**Track ID:** go-function-presence_20261210
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-10
**Status:** [x] Complete (2026-12-15; the last phase #535, the closing ticks with CVE-2026-84445's correction)

## Overview

Six phases, one pull request each, every phase starting at the owner's go. Phase 0 is this track with the reworded criteria. Phase 1 measures on today's releases, in Actions where Go's database is reachable, and writes ADR 0007. Phases 2 to 4 build the restore step, the folder of hand-written advisories and the govulncheck step's new report, test-first. Phase 5 brings the evidence kinds, the texts, the correcting log entry and the ledger in line and closes the track.

Code is written by agents: for each slice a RED agent writes exactly one failing test and a GREEN agent makes it pass with the smallest change; the orchestrator reviews, runs the suites and the lints against the real repository, and commits signed (`conductor/workflow.md`). Documents are written by the orchestrator; the lints are their test.

## Phase 0: the track (this pull request)

### Tasks

- [x] **0.1 The readings**: two read-only readers over main c8c1290, one for code, tests and workflows, one for the documents (given the facts measured the same day); their outputs saved raw under [readings/](./readings/README.md) with checksums before the spec was written
- [x] **0.2 The first measurements** (spec, "The state on 2026-12-10"): a reader of the function table and the inlined-copy records on four real binaries, three of them stripped; govulncheck v1.6.0, unedited, before and after the one symbol is given back, on the three stripped ones, with a local database of four constructed advisories; the report on the shape of a stripped binary's result; the size of grafana server's symbol table
- [x] **0.3 The track**: this folder, `conductor/tracks.md`, `conductor/index.md`; `requirements.md` 6.13 to 6.16 reworded and 6.69 added, with their amendment note; `design.md`, one passage after "Reachability evidence" and one error-handling row; `tasks.md` task group 23 with its coverage; ledger rows 6.13 to 6.16 and 6.69; finding F67's decision in the low-findings sheet
- [x] **0.4 The pull request** (#511): title `conductor: track go-function-presence_20261210, which vulnerable functions each Go binary contains (Req 6.13 to 6.16, 6.69; task 23.1)`, a TL;DR, the four open questions each with its options, costs and a recommendation; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] (2026-12-15, at the close, on main 5230852) The ten FR statements and criteria 6.13 to 6.16 and 6.69 pass the EARS validator in its acceptance-criteria shape; `scripts/lint-conventions.sh`, `scripts/lint-live-evidence.sh .`, `scripts/lint-log-anchors.sh all .` and `scripts/lint-register-dates.sh` green; the link check green over every tracked Markdown file; no em-dashes in the added lines; no closing keyword before an issue number; the readings' checksums verify

## Phase 1: the measurement, its note and ADR 0007 (one pull request, documents only)

What every later phase rests on, measured before anything is built. Local where it can be; in Actions where Go's vulnerability database is needed, because its host is outside the devcontainer's allowlist.

### Tasks

- [x] **1.1 The restore step on today's releases**: the current digest of hardened-app, the three cert-manager images and grafana; every Go binary (`scripts/go-candidates.sh` and `go version -m`); per binary its Go version, whether it keeps its symbol table, the address the scratch step finds, and on grafana's server the address its symbol table names (the control) Done 2026-12-11: [the note](../../../data/go-function-presence-2026-12-11.md), section 1.
- [x] **1.2 govulncheck with Go's database, before and after**: in Actions, on a branch that never merges, read-only on the packages; per binary govulncheck's rows as shipped and with the symbol given back; every row that changes, with the function and what the function table says; each run's id recorded. The owner's go for this phase covers these runs Done 2026-12-11: spike runs 48742388964 to 48744802479 on branch `f67-spike`; the note, section 2.
- [x] **1.3 Time and disk** per binary on the runner, grafana's server included; where the symbol is given back (in place on the exported copy, or a second copy) Done 2026-12-11: the note, section 3.
- [x] **1.4 Go releases and layouts**: the releases in today's images and in the pinned toolchains; the field's offset per release from `runtime/symtab.go`; how the step's suite proves each release (a program built by that release in the test, which downloads the toolchain, or committed small binaries), the choice and its reason Done 2026-12-11: the note, section 4; built per release through `GOTOOLCHAIN` in the test (ADR 0007, decision 1).
- [x] **1.5 The local database**: the four kin-openapi advisories written as OSV records from their fixes; govulncheck reading the folder beside Go's database (one run each, or one run with both); the index files govulncheck needs, generated or committed; what the report needs to join both Done 2026-12-11: the note, section 5; merged into Go's database for one run (ADR 0007, decision 2).
- [x] **1.6 The six statements read with the step**: the functions of CVE-2026-100349, -100351, -100352, -100353 and -84445 from their entries; the answer per function on the binaries the entries measured, against the entries' own answers; CVE-2026-42151 named as structural Done 2026-12-11: the note, section 6; all six as their entries.
- [x] **1.7 The note and the ADR**: `data/go-function-presence-<date>.md` with every command, table and what was not measured; `docs/decisions/0007-...` with the answers to open questions 1 to 4 and what the measurement showed for each; both readings' "Unsure" lists answered or named as open Done 2026-12-11: the note and [ADR 0007](../../../docs/decisions/0007-go-function-presence.md); both readings' "Unsure" lists in the note, section 7.
- [x] **1.8 The pull request**: #517. title `docs: Go binaries measured for their vulnerable functions, stripped or not, ADR 0007 (Req 6.13, 6.69; task 23.2)`; the owner merges (checkpoint). If the measurement shows that a stripped binary of today's releases cannot be read precisely, the pull request says so first and puts the choice to the owner; nothing after it starts

### Verification (orchestrator)

- [x] Every table row in the note comes from a run whose command is in the note; the Actions runs are read through their check runs and uploaded results
- [x] The link check and `scripts/lint-conventions.sh` green; no file outside `data/`, `docs/decisions/` and this folder changed (#517, merged 2026-12-11 as bc3b7f0)

## Phase 2: the restore step (one pull request)

### Tasks (RED agent, GREEN agent, orchestrator commits)

The owner's go: 2026-12-14. One slice per behaviour, in the module phase 1 names: `triage/rescan`, command `cmd/gofunc-address`. Agents ran the pinned go1.25.14 offline, in a container without network, with the eight Go releases of the table beside it; CI downloads them through the Go proxy.

- [x] **2.1** A binary that keeps its symbol table: the step prints the address that table names for `go:func.*` (385ff34)
- [x] **2.2** The same program stripped: the step prints the same address, found through the runtime's module record (0b2cb24)
- [x] **2.3** One case per further Go release the step knows, as phase 1 decided to build it: go1.20 to go1.27, one release each, built through `GOTOOLCHAIN` (f756c77; the test's builds with `-trimpath`, c5d22af)
- [x] **2.4** A binary of a Go release the step does not know: a refusal naming the binary and the release, nothing printed as an address (FR-3) (a51fe99)
- [x] **2.5** A binary whose symbol table names another address than the one found: a refusal naming both (FR-3) (7e471f7)
- [x] **2.6** A found address outside the section its Go release uses (3274f67, 799addb), more than one module record (7f3150e), a file that is not a Go binary, a file that cannot be read (e1814f8): a refusal each, by name
- [x] **2.6b The review round**: a read-only reviewer with files of its own (405 builds, 55 linked by gcc, the ten released binaries of phase 1, 324,000 corrupted files); no wrong address with exit 0 but where the corruption hit the address field itself. Ten points, all taken: a malformed file no longer ends in a Go panic (a60bbd9); only data the program loads is searched (f1f04df); every refusal names the Go release once it is known (928e026); a section's name is printed quoted, so text from the file cannot start a line in the log (0966ef1); a binary for another processor is refused by name (592a659); a build with a Go experiment is read like any other of its release (101e52c); four points that only needed a test or a true comment. The limit on memory and time around the command is phase 4's (4.4)
- [x] **2.7 The wiring of the suite**: the module's job runs it; `scripts/lint-pins.sh` and the Renovate tests untouched or adjusted in the same slice, with the reason
- [x] **2.8 The pull request**: #523; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] The module's suite green under its pinned toolchain; the step run by hand gives the recorded address on the ten released binaries of phase 1's note, section 1 (they replace the four of 0.2), in 3 to 160 ms each

## Phase 3: the hand-written advisories (one pull request)

Re-planned on 2026-12-15, the owner's option A of that day. The plan of 2026-12-10 wrote the four kin-openapi advisories, which Go's database was said to lack. It has held all four since 2026-11-05 (GO-2026-6769, -6795, -6800, -6804), and phase 1's own run 48744802479 names them; the open tracker issues of golang/vulndb were read as "missing". Counted over the 36 Go advisories this repository has had issues for (Go's database as of golang/vulndb e5e5193, 2026-12-11): 21 had a function list on the day the issue was filed, 11 got one 4 to 134 days later, 4 have none. One of the four is live: CVE-2026-137181, openfga v1.18.3 in grafana's server, transferred to 2027-02-08, whose Go entry GO-2026-7047 names no function, so govulncheck reports every one of the module's 1,236 functions it finds. An entry is therefore written only for an advisory whose Go entry is missing or names no function, and the first one is openfga's.

Measured for this plan (govulncheck v1.6.0, offline, on the grafana 13.1.11 server): an entry with the seventeen functions the fix changes is read, and twelve findings name eight of them; a misspelt function reads as absent with no warning, which is why every name is checked against the module's source (3.2); the prefix `x_` is the one the OSV schema (v1.9.3) reserves for a local database, and govulncheck reads `x_DHC-2026-137181`.

### Tasks (RED agent, GREEN agent, orchestrator commits)

- [x] **3.1 RED and GREEN, the check of the folder** (FR-5): `scripts/lint-go-advisories.sh [root]`, thin glue around yamale with the schema `triage/go-advisories.schema.yaml` plus what a schema cannot say, one slice per case: a good entry passes, and so does a folder with none; a key the schema does not name (`symbol` for `symbols`, which govulncheck would ignore without a word); no package; a package with no function; no reference of type FIX; a file whose name is not its id; an id outside `x_DHC-<year>-<number>`; no `functions_read_at`; nothing judged (no yamale, no schema) as exit 2. A validate step, its suite's step, a rule of `docs/CONVENTIONS.md` naming it. Done: 20 cases; besides the plan's, a file that does not parse or holds two JSON values (named with jq's message, never a Python traceback), a version with a leading zero, an event holding both or neither key
- [x] **3.2 RED and GREEN, every named function is in its module** (FR-5): `triage/rescan/cmd/advisory-functions`, standard library only, reads each entry, fetches its module at `functions_read_at` with `go mod download` (the Go checksum database checks it) and parses the package's source; one slice each: every name found; a misspelt one refused by name; a method of a pointer receiver; a package the module does not have; `functions_read_at` outside the entry's affected range. Its suite runs offline through a module proxy of files (`GOPROXY=file://`). A step of the job "go module (rescan tool)". Done: 13 tests; besides the plan's, every entry checked after a refused one, a method of a generic type, a module that cannot be fetched, the caller's module left untouched, a package path govulncheck would not match, an impossible date, a module that asks for a newer Go than the job's
- [x] **3.3 RED and GREEN, the folder merged into Go's database**: `scripts/go-advisories-db.sh <folder> <database directory>`, the form govulncheck reads (`ID/<id>.json`, `index/db.json`, `index/modules.json`, `index/vulns.json`); one slice each: into an empty directory; into a database that has the module; one that lacks it; an entry left out when Go's entry for one of its aliases names a function, with a notice naming both, so the entry can be deleted; an entry kept when Go's entry names none; an id already in the database refused. Phase 4 calls it. Done: 8 cases; besides the plan's, an empty or missing folder merging nothing, the usage, a merge that fails part way leaving the database as it was
- [x] **3.4 The entry**: `triage/go-advisories/x_DHC-2026-137181.json`, openfga's seventeen functions from fix 9b420733, read at v1.18.3, the version grafana ships; checked by 3.1 and 3.2, merged by 3.3 into Go's database, read once by govulncheck against the grafana 13.1.11 server. Done 2026-12-15: all seventeen in the v1.18.3 source; merged into Go's database rebuilt from golang/vulndb e5e5193 (4,960 entries), govulncheck names eight of ours (the rest dropped by `uniqueVulns`, all seventeen in `-mode=extract`) and 1,353 functions for GO-2026-7047
- [x] **3.4b The review round**: a read-only reviewer ran crafted entries through all three checks and govulncheck; six findings, all taken test-first: a package path that is not exactly the module or under it (cleaned into a match by the check, never matched by govulncheck: present functions read absent); a version with a leading zero (the entry dropped by govulncheck without a word); an impossible date (govulncheck fails for every binary); a module asking for a newer Go than the job's; a merge failing part way; the go command's reason lost
- [x] **3.5 The record**: the corrections (the note, section 5: Go's database holds the four, and the functions of phase 1's records for CVE-2026-100349, -100351 and -100353 were the ones git names above a change, not the changed ones; the spec; ADR 0007, a second amendment); the manual's script and error rows; `tasks.md` 23.4; ledger row 6.69 stays `unexercised` until phase 4 runs the merged database
- [x] **3.6 The pull request**: #530; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] Every suite touched green; the lints as validate runs them green; the entry read by govulncheck finds the seventeen functions the log found by hand (2026-12-11), through `-mode=extract`

## Phase 4: the govulncheck step and its report (one pull request)

Re-planned on 2026-12-15, at the owner's go, from what phase 3 measured. The report computes each answer itself, from two things govulncheck prints: the extract (`govulncheck -mode=extract`: every function the binary holds, inlined copies included, once a stripped binary has its symbol back) and the OSV entries of its scan (each advisory's packages and functions). govulncheck's own findings are not used for the answer, because they hide the unexported functions of a package where an exported one is found (`uniqueVulns`: eight of openfga's seventeen). Its scan still decides which advisories affect the binary's module versions, the standard library by the binary's Go version, and its operating system and processor. Measured on 2026-12-15, offline: a scan of the extract gives the same ten advisories on the grafana 13.1.11 server as a scan of the binary, in 0.6 s instead of 2.2 s (the extract itself 5.0 s); jq finds openfga's seventeen among the server's 395,478 functions in 2.4 s; the stripped cert-manager-webhook's extract lists 0 functions, and 86,757 once objcopy has given the symbol back.

### Tasks (RED agent, GREEN agent, orchestrator commits)

- [x] **4.1 RED and GREEN, the report** (FR-4): `scripts/go-function-report.sh <label>=<directory>...`, which replaces `govulncheck-report.sh` in the step; a directory holds one binary's `extract.json` and `scan.json` and, when the step wrote them, `refused` and `unverified`. One slice each: listed functions present, naming every one the binary holds, also those govulncheck hides; the package present with no listed function; no listed package present; not measured because the advisory names no function; an advisory that lists a package without functions, present when the package is; an import limited to another operating system or processor not counted; a binary the step refused, not measured with its reason whatever else the directory holds (FR-3); a hand-written entry whose names are not all in the source of the binary's module version, not measured with that reason; Go's entry naming no function and the folder's entry for one of its aliases, one row, the folder's, each row naming its source (FR-5); input that cannot be read, named in place, exit 1, and a binary no advisory affects saying so
- [x] **4.2 RED and GREEN, the names at the binary's version**: `advisory-functions -version <v>` checks the names in the source of that version instead of `functions_read_at`, because a function renamed in a later release would read as absent
- [x] **4.3 RED and GREEN, the scan of one image**: `scripts/go-function-scan.sh <rootfs> <output directory> <local database>`, every Go binary in turn, its suite with stand-ins for the tools: a binary that keeps its symbol table read as it is; a stripped one given its symbol back by objcopy at the address `gofunc-address` prints, run under a limit of memory and time; a refusal, an exit other than 0 or a limit reached written as `refused` with the reason, and govulncheck not run on that binary; the hand-written entries whose module the binary carries checked at that module's version (4.2), a failure written to `unverified`; the counts the evidence gate reads
- [x] **4.4 The step in `build.yml`**: the govulncheck step calls 4.3 and 4.1; the evidence gate red on a refused binary, naming it and its Go version (FR-3); the legend says what each answer permits and that presence is not a call; the trust table's row names objcopy; the old `govulncheck-report.sh`, its suite and its validate step removed; `scripts/lint-workflow-policy.sh` and the step lints green
- [x] **4.5 The live exercises** (FR-9): the pull request builds cert-manager and grafana (a definition comment touched if nothing else builds them); the summaries show a stripped binary's absent function as absent and openfga's entry measured, seventeen of seventeen present; one drill commit makes the step meet an unknown layout, the evidence gate red naming the binary, the next commit restores it; run ids in the pull request
- [x] **4.6 The record**: ledger rows 6.13, 6.16 and 6.69; one log entry; `tasks.md` 23.5
- [x] **4.7 The pull request**: #533; the owner merges (checkpoint)
- [x] **4.4b The review round**: a read-only reviewer with real binaries and the real govulncheck; seven findings, all taken test-first (LOG 2026-12-15): an advisory answered per module, the package govulncheck drops for `go.` modules read as not measured, one module per hand-written entry, replaced modules, the symbol and not the section deciding "stripped", the memory-limit comment, the list of files on its own descriptor. The owner's option A of 2026-12-15: govulncheck's own database and the folder's, two lookups (ADR 0007, third amendment)

### Verification (orchestrator)

- [x] Every suite touched green; the lints as validate runs them green; no step after the scan gate changed (FR-10): the govulncheck step, its evidence gate and the upload of the scan reports changed, all before or beside the scan gate's place in the order they always had

## Phase 5: the triage rules, the texts, the record (one pull request)

### Tasks

- [x] **5.1 RED and GREEN, the kind `callers`** (FR-7) in `scripts/lint-log-anchors.sh`: accepted in the cited section and in the `Evidence kind (<CVE>):` form; the six current statements pass unchanged
- [x] **5.2 The texts** (FR-8, orchestrator; the lints are the test): every place the documents reading lists, corrected: the triage README's table and kinds, the manual, the lane graphs, the design's passage and Decision 7, `tasks.md` task 7.5, the README's sentence on reachability evidence, the comments of `scripts/govulncheck-report.sh` and its suite, the hand-run scripts' headers
- [x] **5.3 The correcting log entry** (FR-8): the readings of 2026-07-26 to 2026-10-13 that read govulncheck's results on a stripped binary, each named; the six statements read with the step, per function, against their entries
- [x] **5.4 The record and the closing ticks** (2026-12-15: ledger rows 6.14 and 6.15, F67 marked done, the criteria ticked; the closing ticks with CVE-2026-84445's correction, the owner's option A): ledger rows 6.14 and 6.15; finding F67 in the low-findings sheet marked done; `tasks.md` group 23; this plan, `conductor/tracks.md`, `metadata.json`, `conductor/index.md`
- [x] **5.5 The pull request**; the owner merges (checkpoint): #535, merged 2026-12-15 as 5230852

## Final verification

- [x] Every FR's acceptance criteria ticked with the pull request or run that shows it (eighteen of eighteen, FR-2's second and FR-10 with their deviations)
- [x] Ledger rows 6.13 to 6.16 and 6.69 `exercised`
- [x] The track's deviations, if any, listed below with their reason

## Deviations

| Date | Phase | What | Why |
| --- | --- | --- | --- |
| 2026-12-10 | 0 | The two readings are kept as `.txt`, not `.md` | Each quotes one link relative to the file it quoted, and the link check reads every tracked `.md` file; the bytes are as written and the checksums are of those bytes |
| 2026-12-14 | 2 | Slice 2.6 checks the section each Go release uses, `.rodata` up to go1.25 and `.gopclntab` from go1.26, where the plan said "outside the function table" | Measured for all eight minors of ADR 0007's table (spike run 49299227312): up to go1.25 the address never lies in the function table, so the plan's check would have refused every such binary |
| 2026-12-14 | 2 | A binary that keeps its symbol table is read through the module record too, and refused when no record is found | FR-3 asks for the comparison; without the record there is none to make |
| 2026-12-14 | 2 | The suite needs the Go proxy for seven of its eight releases; `go test -short` leaves those cases out and says so | ADR 0007, decision 1: no binary is committed. CI runs without `-short` |
| 2026-12-15 | 3 | No kin-openapi entry; one entry, openfga's; a check that every named function is in its module's source; the id prefix `x_DHC-` | Go's database holds the four kin-openapi advisories since 2026-11-05. A misspelt function reads as absent in govulncheck without a warning. The OSV schema refuses `DHC-` and reserves `x_` for local databases. The owner's option A of 2026-12-15 |
| 2026-12-15 | 3 | A review round of six findings added to the phase, and the check of names at the binary's own module version moved into phase 4 | The reviewer showed three ways an entry passes every check yet govulncheck reads it wrongly; a check at the binary's version needs the build, which phase 4 wires |
| 2026-12-15 | 4 | Two lookups (govulncheck's own database and the folder's) instead of one merged database | The owner's option A: a merged database means downloading Go's, whose address Req 7.13 would then ask to be declared; ADR 0007, third amendment |
| 2026-12-15 | 4 | One notice per Go binary with its answers counted | The job summary cannot be read through the API; the notices are, so the live exercise is checkable from the devcontainer |
| 2026-12-15 | 4 | FR-2's second criterion shown on cert-manager alone | No stripped grafana binary of a release carries a finding whose package is present and its functions absent: both plugins read every advisory as "listed functions present" (build run 49549494201; phase 1's note, section 2, foresaw it). cert-manager-webhook's GO-2026-6975 row shows the criterion's point |
| 2026-12-15 | 4 | FR-10 as written is not met: #533 added comments to `image/cert-manager-webhook/image.yaml` and `image/grafana/image.yaml`, and changed two steps after the scan gate, the govulncheck evidence gate and the upload of the scan reports | Task 4.5 planned the comments; the gate reads the scan's refusals and the upload carries `gv/`. What FR-10 protects holds: no flag of a definition changed, govulncheck stays v1.6.0, and Trivy stays the only gate on a finding. Found by the read-only check of the criteria at the close |
| 2026-12-15 | 5 | Six statements read on the builds their entries measured, not on today's | grafana 13.1.11 carries none of the six advisories' module versions, so the step gives no row (build run 49549494201); the scripts of main 94f63b7 were run here on 13.1.7, 13.1.5 and 13.0.4 (LOG 2026-12-15) |
| 2026-12-15 | 5 | CVE-2026-84445's statement does not meet 6.14 as reworded; ledger row 6.14 set to `defect` | Two listed gRPC transport functions present in the three 13.1.5 binaries, their callers unread; no supported build carries grpc in range today. What is appended for it is the owner's call |
| 2026-12-15 | close | CVE-2026-84445's claim corrected by a later `under_investigation` statement, row 6.14 `exercised` again | The owner's option A of 2026-12-15, after #535 put it; the first correction under the F23 rule |
