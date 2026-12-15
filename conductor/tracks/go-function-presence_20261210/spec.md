# Track specification: Which vulnerable functions each Go binary contains, read from the binary itself

## Overview

**Track ID:** go-function-presence_20261210
**Type:** feature
**Priority:** medium (no clock: no statement today rests on govulncheck; the precision is used at the next decision on a Go finding)
**Created:** 2026-12-10
**Author:** the owner, drafted by the agent
**Spec source:** low finding F67 of the requirements check (`conductor/tracks/requirements-check_20261122/low-findings.md`), re-read on 2026-12-10 against govulncheck's own source; the owner's question of that day, "what is the most precise way here to measure if a binary contains a vuln? This is what we should be doing and changeing the reqs accordingly", and the owner's decision "A please!": route A, a step of this repository's own in CI that reads every Go binary precisely, stripped or not, with the caller clause in 6.14; Req 6.13 to 6.16 reworded and 6.69 added by this track's pull request; `.specs/dhc-catalogue-mvp/tasks.md` task group 23, added by this track's pull request

### Description

A Go binary carries two lists of its functions. The **symbol table** is removed when the binary is built with `-s` ("stripped"). The **function table** (`.gopclntab`) is always kept, because Go needs it at runtime; beside it the runtime keeps a record of every function the compiler **inlined**, that is pasted into another function instead of keeping a copy of its own.

The most precise thing a binary can say about a vulnerability is whether each function the advisory names is compiled into it, as a copy of its own or as an inlined copy. If a function is in neither place, the binary cannot run it. Whether a present function is actually run is a further question that the binary alone cannot answer; it needs a reading of its callers or of the source.

govulncheck in binary mode (pinned v1.6.0; v1.10.0, which Renovate offers in #509, is the same in every line quoted here) reads exactly this, but only when the binary keeps its symbol table: it needs one symbol, `go:func.*`, to find the inlined-copy records. Without it, it assumes every function the advisory names is present and prints them all as found. Four of the five images with Go binaries are stripped all through: hardened-app and the three cert-manager definitions build with `-s`, and grafana's bundled plugins come stripped from Grafana. Only grafana's server keeps its symbol table.

So on most of our binaries the govulncheck table in a pull request lists functions that are not there, and six texts of this repository say a stripped binary looks like "module only", which it never does. Req 6.13 to 6.16 are written around govulncheck's level names rather than around what is measured: 6.15 accepts "symbol" level as evidence for a claim that 6.14 forbids at the same level.

This track makes the measurement precise on every Go binary, stripped or not, and rewrites the four criteria around it:

- a step of this repository's own finds the address of `go:func.*` in a stripped binary from the runtime's own module record and gives that one symbol back to a copy of the binary; govulncheck, unedited, then reads the function table and the inlined copies exactly as it does on an unstripped binary (open question 1, drafted to this; measured on three of our stripped binaries on 2026-12-10);
- an advisory that Go's vulnerability database lacks gets its list of functions from an entry under `triage/`, which names the fix it was derived from, and govulncheck reads that entry as a second, local database (open question 2);
- the report says in words what each row means: a listed function present, the package present without the functions, no listed package present, or not measured with the reason;
- a present function forbids "not affected, code never run" unless the log shows every call into it in code the image's entrypoint never runs (the caller clause, the owner's decision of 2026-12-10).

### What changes for whom

- **A reviewer of a "not affected" statement** finds in the pull request's build summary, per Go binary and finding, which listed functions are present and which are not, true for stripped binaries too. Today, on cert-manager, every row reads "symbol" whether the function is there or not.
- **A triager** whose advisory Go's database lacks, or whose Go entry names no function, writes the advisory's functions into one file under `triage/`, naming the fix, and the next build of the image measures them. Today that is a hand-run script per CVE. Counted on 2026-12-15 over the 36 Go advisories this repository has had issues for: 15 had no function list in Go's database on the day the issue was filed; the four kin-openapi advisories this line named until then got theirs on 2026-11-05 and 2026-12-09, and the one live today is openfga's (CVE-2026-137181).
- **A contributor** sees the same jobs. The govulncheck step's table changes its words, and the step that gates the evidence fails, naming the binary and its Go version, when a binary cannot be read precisely: for example a grafana release whose binaries are built with a Go version the restore step does not know yet.
- **A fork** configures nothing new.

### Background

- **2026-07-26 to 2026-09-03:** the log read govulncheck's "symbol" results on grafana's two stripped plugins as reachability (LOG:573-575, 768-769) and elsewhere said stripping degrades govulncheck to module level (LOG:347-351, 1261-1262). Both readings are wrong; the readings of this track list every such place.
- **2026-10-13:** a hand measurement of grafana 13.1.7 found govulncheck naming `net/http.ServeContent` as found in the zipkin plugin, whose function table has none of it, and read govulncheck's source: without a symbol table it substitutes every known function ("go.mod-level precision", golang/go#57764). The log then mapped that to the report's "not measured" row, which the report never prints for it (LOG:2023-2026).
- **2026-12-02:** finding F22's fix made every execute-path statement name its evidence kind (`govulncheck`, `function-table`, `structural`). Of the six statements, five are `function-table` and one is `structural`; none is `govulncheck`, because for the kin-openapi CVEs Go's database has no advisory and govulncheck printed nothing.
- **2026-12-03 and 2026-12-09:** low finding F67, "never cite a module-level result" unchecked, was put twice. On 2026-12-10 the re-reading found that its premise was the wrong model, and the owner asked for the most precise measurement and the requirements to follow it.

### The state on 2026-12-10

Read at main c8c1290. Every binary below was copied out of an image on this machine (older than today's releases: grafana `13-alpine3.23`, cert-manager-webhook `1-alpine3.23`, hardened-app `0.1.0-alpine3.23`) and read in a container without network.

Measured:

- **A reader of the function table and the inlined-copy records works on stripped binaries.** Built on govulncheck v1.6.0's own table-reading code (`internal/gosym`, BSD-3-Clause), it finds `go:func.*` through the symbol table where there is one and, where there is none, through the runtime's module record (`runtime.firstmoduledata`), found by looking for the address of the function table. On grafana's server, which keeps its symbol table, both ways give the same address. The field moved between Go releases: offset 320 up to go1.26, 344 from go1.27, where three fields were added (`runtime/symtab.go` at tag go1.27.0); the first run on hardened-app failed until the reader knew that.

  | Binary (image, Go) | Symbol table | Functions | Only as inlined copies | `net/http.parseRange` | kin-openapi `openapi3filter.ValidateRequest` | `strings.HasPrefix` |
  | --- | --- | --- | --- | --- | --- | --- |
  | grafana server (grafana, go1.26.5) | kept | 413,988 | 34,121 | present | absent | present |
  | zipkin plugin (grafana, go1.26.3) | stripped | 35,828 | 5,749 | absent | absent | inlined only |
  | cert-manager-webhook (go1.26.5) | stripped | 91,301 | 7,369 | absent | absent | inlined only |
  | hardened-app (go1.27.0) | stripped | 6,026 | 2,465 | absent | absent | inlined only |

  It agrees with the log's hand measurements: `parseRange` present in grafana's server and absent from its plugins (2026-10-13), kin-openapi's request validator absent from the server (2026-10-21).
- **govulncheck, unedited, reads stripped binaries precisely once one symbol is given back.** govulncheck v1.6.0 built from its tag (its dependencies taken from the local module cache, its binary-mode code unchanged), a local database of four constructed standard-library advisories, and GNU objcopy 2.40 adding the single symbol `go:func.*` at the address the module record gives:

  | Advisory (constructed) | Function | Stripped, as shipped | With the one symbol given back |
  | --- | --- | --- | --- |
  | net/http | `parseRange`, `ServeContent` | symbol, all three binaries | package (the functions absent), all three |
  | strings | `HasPrefix` | symbol | symbol: present as an inlined copy |
  | crypto/tls | `decodeInnerClientHello` | symbol | symbol on cert-manager-webhook and the zipkin plugin; package on hardened-app, where it is absent |
  | unicode/utf8 | `RuneLen` | symbol | symbol: present as an inlined copy |

  Every answer with the symbol given back equals the reader's answer for the same function. Without it, every row is "symbol", as govulncheck's own test for stripped binaries expects (`cmd/govulncheck/testdata/strip`, an empty `main` importing `golang.org/x/text/language`, built with `-s -w`, fifteen functions "found").
- **Our report renders a stripped binary's rows as "symbol".** `scripts/govulncheck-report.sh` fed the shape of that test's result prints `| symbol | GO-2021-0113 | ... | Parse |`.
- **The size the symbol table would cost**, for the other route (keeping it in our own builds): 53.0 MB of grafana server's 511.6 MB (`.symtab` and `.strtab`, 10.4%).

Read, not measured:

- govulncheck v1.6.0 and v1.10.0 handle a stripped binary with the same code (`internal/vulncheck/binary.go`, `internal/buildinfo/additions_scan.go` identical) and both keep the comment "We currently cannot detect inlined symbols for stripped binaries (see #57764)".
- With a symbol table, a "module only" row means none of the advisory's packages is in the binary; for an advisory that names no package, govulncheck counts every function of the module as vulnerable (`internal/vulncheck/vulncheck.go`, `ForSymbol`).
- The change surface, from the two readings under [readings/](./readings/README.md): the govulncheck step and its evidence gate in `build.yml`, `scripts/govulncheck-report.sh` and its suite, `scripts/lint-log-anchors.sh` and its suite; in the documents, every place that equates "symbol" with "called" or a stripped binary with "module only" (the documents reading lists them with a verdict each); ledger rows 6.13 to 6.16, whose evidence partly cites log entries that hold no govulncheck result.

Not measured, and the subject of phase 1:

- the restore step on today's releases of every image with Go binaries, and on grafana's server as a control (the address it finds equal to the symbol table's);
- the time and disk the step adds per binary, grafana's server being 512 MB, on a runner where the govulncheck step already frees disk before Grype;
- how the step's tests prove each Go release's layout (a program built by that release, stripped and unstripped);
- govulncheck reading a local database of hand-written entries beside Go's database, and the report joining both;
- the six statements' functions read again with the step (100349, 100351, 100352, 100353 and 84445 from their entries' lists; 42151 is structural).

## Functional requirements (EARS)

Each requirement is one EARS statement that passes the repository's validator (`node .claude/skills/ears-notation/scripts/ears-validator.js`, run over the statements in its acceptance-criteria shape); the notes beneath it carry the detail the statement binds.

### FR-1: The measurement comes first (Req 7.11; workflow principle 1)

THE Repository SHALL record, before its govulncheck step changes, one measurement of its restore step on every Go binary of today's releases and on grafana's server as a control, in a note under data/, and SHALL record every decision that measurement settles in an ADR under docs/decisions/.

Notes: the precedent is task 18.2 (ADR 0005). The ADR is 0007; 0006 is reserved for the Kyverno track. The measurement's code is scratch, quoted in the note; the shipped step is written test-first in phase 2.

**Acceptance criteria:**

- [x] The note holds, per binary of today's releases, its Go version, whether it keeps its symbol table, the address the step finds and, where a symbol table exists, the address it names; govulncheck's answer with Go's database before and after the symbol is given back; the time and the disk each binary costs (data/go-function-presence-2026-12-11.md, sections 1 to 3; #517)
- [x] Every item of both readings' "Unsure" lists is answered in the note or named there as still open, with its reason (the note, section 7; #517)
- [x] ADR 0007 states the answers to open questions 1 to 4 and what the measurement showed for each (ADR 0007, decisions 1 to 4; #517)

### FR-2: Every Go binary read precisely, stripped or not (Req 6.13)

WHEN a pull request builds an image THE Scan Pipeline SHALL read, for every Go binary in that image, which listed vulnerable functions that binary contains, standalone or as an inlined copy, also when that binary has no symbol table.

Notes: drafted to open question 1. The restore step is a small Go program of this repository's own, standard library only: it reads the binary's Go version, finds the runtime's module record by the address of the function table, reads the field that holds `go:func.*` at the offset that Go release uses, and prints the address. The workflow gives that symbol back to the exported copy of the binary with objcopy and runs govulncheck, unedited and pinned as today, on that copy. A binary that keeps its symbol table is read as it is. The step stays where it runs today, on the pull request path, linux/amd64.

**Acceptance criteria:**

- [x] The step's suite: for one program built stripped and unstripped by each Go release the step knows, the address it finds equals the one the unstripped build's symbol table names (`TestGofuncAddress_PrintsTheRightAddressForEveryGoMinorItKnows`; #523, job "go module (rescan tool)" green, run 49316871892)
- [x] On the pull request of phase 4, the build summary of cert-manager and of grafana shows, for a stripped binary, a finding whose function is absent as "package present, functions absent", where today it reads "symbol" (cert-manager: build run 49549494201, the webhook's GO-2026-6975 "1 package present without a listed function"; grafana's half not possible on any release, plan's deviations 2026-12-15)

### FR-3: What the step does not know, it does not guess (Req 6.13, 6.16)

IF a Go binary was built by a Go release whose layout that restore step does not know, or that step finds an address other than one that binary's own symbol table names, THEN THE Scan Pipeline SHALL report that binary as not measured, naming it and its Go version, and SHALL fail that build's evidence step naming it.

Notes: the rule of finding F21 (2026-12-02): that the evidence exists is gated, its findings are not. A binary that cannot be read precisely must never be read by govulncheck's fallback, which prints every function as found. Example: a grafana release built with a Go version the step has no entry for turns the grafana pull request red at "govulncheck evidence gate (Req 6.13)", naming the plugin and the version, until the step learns that layout (one entry and one test case).

**Acceptance criteria:**

- [x] The step's suite: a binary of an unknown Go release, and a binary whose symbol table names another address than the one found, each end with a refusal naming the binary and the reason (`TestGofuncAddress_RefusesABinaryOfAGoReleaseItDoesNotKnow`, `..._RefusesABinaryWhoseSymbolTableNamesAnotherAddress`; #523)
- [x] The evidence gate's own check: a build where the step refused one binary is red naming it (drill commit 2e2fe20 of #533, build run 49552799922, red naming cert-manager-webhook and hardened-app)

### FR-4: The report says what each row means (Req 6.13)

THE Scan Pipeline SHALL report each finding of each Go binary as one of: listed functions present, naming each; the package present with no listed function; no listed package present; or not measured, with its reason.

Notes: the four answers replace govulncheck's level names in the table. "Not measured" has exactly these reasons: the advisory names no function; the binary could not be read precisely (FR-3). The legend under the table says what each answer permits (Req 6.14 to 6.16) and that presence is not a call.

**Acceptance criteria:**

- [x] The report's suite: one case per answer, the four reasons kept apart, and a binary marked not measured by the step rendered as such whatever govulncheck printed for it (`go-function-report_test.sh` cases 1 to 4, 8, 9, 20 to 22; #533)
- [x] No text of the report or its legend says "reachable" for a present function (build.yml's legend, "Presence is not a call"; #533)

### FR-5: Where the list of functions comes from (Req 6.69)

WHEN THE Scan Pipeline measures a finding under criterion 6.13 THE Scan Pipeline SHALL take that finding's vulnerable functions from its advisory's entry in Go's vulnerability database and otherwise from that advisory's entry under triage/go-advisories/, which names the fix it was derived from.

Notes: drafted to open question 2. An entry is an OSV record, the format Go's database uses, one file per advisory, written by hand from the fix: the module and the affected versions, each package with its functions, the CVE and GHSA aliases, and the fix as a reference. govulncheck reads the folder as a second, local database in a second run per binary; the report joins both runs. An entry is written only while Go's entry is missing or names no function, and the merge leaves it out once Go's entry names one (re-planned 2026-12-15). Every function an entry names is checked against its module's source at the version the entry was read from, because govulncheck reads a misspelt name as absent without a word. Example: openfga's entry names the seventeen functions its fix 9b420733 changes, read at v1.18.3, and grafana's next pull request measures them where the triage of 2026-12-10 ran `go tool nm` by hand.

**Acceptance criteria:**

- [x] The suite of the check that reads the folder: an entry that is not an OSV record, that names no package or no function, or that names no fix, fails naming the entry; and the suite of the check of the names: a function its module's source lacks fails naming it (`lint-go-advisories_test.sh` cases 3, 4, 5, 9, 10, 15; `TestAdvisoryFunctions_RefusesAMisspeltNameByName`; #530)
- [x] On the pull request of phase 4, grafana's build summary carries the openfga entry from the folder, with the answer the log's hand measurement gave (seventeen of seventeen present, 2026-12-10) (build run 49549494201's notice, "x_DHC-2026-137181: listed functions present"; the seventeen named in the same scripts' report on 13.1.11, LOG 2026-12-15, the correcting entry)

### FR-6: The caller clause (Req 6.14)

IF a vulnerable function is compiled into a binary, standalone or as an inlined copy, THEN THE Triage Process SHALL NOT record that finding as not_affected with justification vulnerable_code_not_in_execute_path for that image unless triage/LOG.md shows that every call into that function lies in code that image's entrypoint never runs.

Notes: the owner's decision of 2026-12-10. Example of the clause at work: CVE-2026-100352, kin-openapi's JSON Schema 2020-12 validator, is present in grafana's server, and the switch that turns it on sits only in a function nothing calls (LOG 2026-10-23); the statement stands. Example of the clause refusing: the drill's `ParseUnverified` was present and `/whoami` called it (LOG 2026-10-18). Held at review, as today: the subject is THE Triage Process (design Decision 7).

**Acceptance criteria:**

- [x] The triage README's table of answers and the manual say what a present function forbids and what the caller clause asks for, with these two examples (triage/README.md, the table of answers and its two examples; docs/user-manual.md, the evidence section; task 23.6)

### FR-7: The evidence kinds follow the measurement (Req 6.15)

IF a statement with justification vulnerable_code_not_in_execute_path cites a triage/LOG.md entry that names no evidence kind of govulncheck, callers, structural or function-table THEN THE CI Pipeline SHALL fail validation naming that statement.

Notes: `govulncheck` now means the report of FR-4 shows every listed function absent from that binary (the package present without them, or no listed package present). `callers` is new: a present function and every call into it, with the code that holds the call and why it never runs (FR-6). `structural` is unchanged. `function-table` stays accepted for the five entries that use it and for a hand reading of a binary the step cannot read; it is not the kind for a new statement on a binary the report measures. Example: CVE-2026-100352's entry would read `callers` if written today; it is not edited (entries already written are not).

**Acceptance criteria:**

- [x] `scripts/lint-log-anchors.sh`'s suite: `callers` accepted in both forms, every other case as today (`lint-log-anchors_test.sh` cases 9j and 9k; task 23.6)
- [x] The six current statements pass unchanged (`lint-log-anchors.sh all .` green, no statement changed; task 23.6)

### FR-8: The texts say what is measured (Req 6.13 to 6.16)

THE Repository SHALL describe in every document, script comment and workflow note that names govulncheck's answers what the answer of criterion 6.13 measures, and SHALL NOT describe a present function as reachable or a stripped binary as producing a module-only result.

Notes: the documents reading lists every place with its verdict. Examples: `triage/README.md:200-202`, `design.md:1924-1930`, `build.yml:987-989`, `scripts/govulncheck-report.sh:16-23`. Log entries are not edited: one new entry corrects the readings of 2026-07-26 to 2026-10-13 where they read govulncheck's results on a stripped binary, naming each, and reads the six statements' functions with the step.

**Acceptance criteria:**

- [x] A search for the reading's places finds each one corrected or named in the correcting log entry (the text pass of task 23.6; the log places named in LOG 2026-12-15, the correcting entry)
- [x] The log entry carries, per statement, the step's answer for each listed function and whether it agrees with the entry it cites (LOG 2026-12-15, the correcting entry, its list of each listed function)

### FR-9: The live exercises and their record (Req 7.11)

THE Repository SHALL record for criteria 6.13 to 6.16 and 6.69 one live exercise each, with its evidence, in docs/live-evidence.md and in triage/LOG.md.

Notes: 6.13: a pull request building cert-manager and grafana whose summary shows a stripped binary's absent function as absent. 6.16 and FR-3: a drill commit that makes the step meet an unknown layout, the evidence gate red naming the binary, the next commit restores it. 6.69: grafana's pull request with the kin-openapi entries. 6.14 and 6.15: the log entry of FR-8, which reads the six statements with the step.

**Acceptance criteria:**

- [ ] Ledger rows 6.13 to 6.16 and 6.69 are `exercised`, each citing its log entry and its run (open: rows 6.13, 6.15, 6.16 and 6.69 exercised; row 6.14 `defect` until the owner decides what is appended for CVE-2026-84445, LOG 2026-12-15)

### FR-10: What stays as it is (Req 6.13, 7.5)

THE Repository SHALL keep Trivy as the only check that fails a build on a finding, govulncheck pinned and unedited, and every build flag of every definition unchanged.

Notes: the findings of the step are evidence, never a gate (design, "Reachability evidence"). `-s` stays in the four definitions: keeping the symbol table was the other route (10% of grafana server's size, and no help for grafana's plugins, which Grafana strips). The six statements and their entries are not edited. No machine compares a statement with the report (open question 3).

**Acceptance criteria:**

- [x] The diff of the track's pull requests touches no `image/*/image.yaml` and no step of build.yml after the scan gate (not as written: #533 added comments to two definitions and changed two steps after the scan gate; what FR-10 protects holds, plan's deviations 2026-12-15)

## Scope

### In scope

- The measurement, its note and ADR 0007 (FR-1)
- The restore step with its suite, and its use in the govulncheck step (FR-2, FR-3)
- The report's four answers (FR-4)
- The folder of hand-written advisories, its check, and the second, local run (FR-5)
- The caller clause and the evidence kinds (FR-6, FR-7)
- The texts, the correcting log entry, the ledger rows (FR-8, FR-9)

### Out of scope

- A machine comparison of each statement with the report (open question 3, drafted out of this track)
- Non-Go binaries (valkey is C): Trivy's package match stays their measure
- arm64: the pull request builds linux/amd64 only (design, "Reachability evidence")
- Declaring govulncheck's database address under `feeds:` (Req 7.13): seen by the code reading, not changed here, kept for later
- Whether a present function is called, by machine (source call graphs, disassembly): the caller clause asks it of the log entry

## Dependencies

| Dependency | Type | Status | Notes |
| --- | --- | --- | --- |
| govulncheck pinned v1.6.0 | tool | Renovate #509 offers v1.10.0 | Both read a stripped binary with the same code; the step does not depend on the version |
| GNU objcopy on the runner | tool | part of the runner image (binutils) | Phase 1 confirms the version on the runner; it is named in the trust table's row beside govulncheck |
| Go's runtime layout per release | upstream | known for go1.20 to go1.27 by reading `runtime/symtab.go` | A new Go release can move the field; FR-3 refuses until the step knows it |
| The `triage/rescan` Go module and its job "go module (rescan tool)" | code | exists | Drafted home of the step (open question 1); a new module would add a required check, which is the owner's act on the ruleset |
| The accepted-risk entries of grafana | state | all sixteen lapse on 2026-12-12 | From that day every pull request is red at the exception lint until the owner's grafana decision is carried out; not this track's to settle |

## Risks

| Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- |
| The step reads a wrong address on a Go release whose layout it believes it knows | low | govulncheck reads the wrong records: a present function could read absent | FR-3: the address must lie inside the function table, as it does on every binary measured, and on every binary that keeps its symbol table the two must agree; the suite builds one program per known release |
| A Go release moves the field | certain over time (it moved at 1.27) | the pull requests of that image are red at the evidence gate | One entry and one test case per release; the red names the binary and the version, so the cause is read off the message |
| The exported copy of a large binary plus objcopy's output exhausts the runner's disk | unknown until measured | the build fails before Grype | Phase 1 measures it; the symbol is given back in place on the exported copy, which is thrown away |
| A hand-written advisory names the wrong functions | medium | the report reads "absent" for a function that is vulnerable under another name | The entry names the fix it was derived from; review reads the fix against the list; the log entry that cites the report also cites the entry |
| govulncheck changes its handling of stripped binaries | low | the given-back symbol becomes unnecessary or is read differently | The step's control on grafana's server and the suite's builds show it on the next Renovate bump |

## Open questions (the owner's calls)

Each is drafted to its recommendation; the pull request that carries this spec puts each with its options and costs. Answered before the spec: route A (a step of this repository's own in CI, the owner, 2026-12-10), with the caller clause in 6.14.

- [x] 1. How route A reads a stripped binary: give govulncheck back the one symbol it needs and let it read, unedited (drafted, measured on three stripped binaries); or a reader of our own built on govulncheck's table-reading code, carried as files of a third party (measured: the same answers; costs a checksum criterion for carried code, a licence notice, and one of the three files changed, because it imports a package internal to govulncheck); or a decoder of our own from Go's format (no carried code, most code of our own). Keeping the symbol table in our builds (route B) was not taken. The step's home is drafted as a command of the `triage/rescan` module, whose job already runs its tests **Answered 2026-12-11 in [ADR 0007](../../../docs/decisions/0007-go-function-presence.md), decision 1, as drafted:** the symbol given back by objcopy in place on the scan's exported copy, govulncheck unedited; the step a command of `triage/rescan`, its offsets a table of Go minor releases.
- [x] 2. Where the functions of an advisory missing from Go's database are written: an OSV record per advisory under `triage/go-advisories/`, read by govulncheck as a local database (drafted); or a plain list per advisory, turned into that database by a script; or a line in the log entry, read by the report **Answered 2026-12-11 in ADR 0007, decision 2, as drafted:** OSV records under `triage/go-advisories/`, merged into Go's database for one run; an advisory whose fix changes no function is measured in phase 3 first.
- [x] 3. A machine comparison of each "not affected" statement with the report: not in this track, put again once the report has run on real pull requests (drafted); or in the build of a pull request, for the statements of the image it builds; or in the daily rescan, for every digest **Answered 2026-12-11 in ADR 0007, decision 3, as drafted.**
- [x] 4. govulncheck keeps running as the source of Go's advisories and their functions (drafted); or the step asks Go's database itself, which would make its address a declared feed (Req 7.13) **Answered 2026-12-11 in ADR 0007, decision 4, as drafted.**

## References

- `.specs/dhc-catalogue-mvp/requirements.md` Req 6.13 to 6.16, 6.69, 7.5, 7.11 and the amendment note of 2026-12-10; `.specs/dhc-catalogue-mvp/tasks.md` task group 23 and task 7.5; `design.md` Decision 7 and "Reachability evidence"
- `.github/workflows/build.yml` steps "govulncheck reachability (Req 6.13)" and "govulncheck evidence gate (Req 6.13)"; `scripts/govulncheck-report.sh`, `scripts/go-candidates.sh`, `scripts/lint-log-anchors.sh`, each with its suite; `triage/upstream/checks/grafana-*-symbols.sh`
- `triage/README.md`, "Reachability evidence (govulncheck)" and the evidence kinds; `triage/LOG.md` 2026-07-26 to 2026-10-23 and 2026-12-02
- `conductor/tracks/requirements-check_20261122/low-findings.md`, finding F67
- [readings/](./readings/README.md): the two readings of 2026-12-10, raw
- Upstream, read on 2026-12-10: golang.org/x/vuln at tags v1.6.0 (commit 19b0bb6a272792b9afa8a6983c3e9b9a1816947f) and v1.10.0 (commit ef4cb2f7cae47fe3e21fc596455f694951867b29): `internal/vulncheck/binary.go`, `vulncheck.go`, `witness.go`, `internal/buildinfo/additions_scan.go`, `additions_buildinfo.go`, `internal/gosym/additions.go`, `cmd/govulncheck/testdata/strip`; golang/go `src/runtime/symtab.go` at go1.25.7 and go1.27.0; golang/go#57764
- `conductor/workflow.md`, principles 1 to 5; `CLAUDE.md`, "Use real, industry-standard tools over bespoke code"
