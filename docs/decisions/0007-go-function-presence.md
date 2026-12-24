# ADR 0007: Which vulnerable functions a Go binary contains, stripped or not

Date: 2026-12-11 · Status: **accepted** 2026-12-11 by the merge of #517 (measured that day, spike runs 48742388964 to 48744802479), **amended 2026-12-14** (the table holds a section beside each offset; see the amendment below), **amended 2026-12-24** (arm64 is read, the table keyed by Go release and processor; see the last amendment) · Requirements: Req 6.13 to 6.16, 6.69, 7.5, 7.13; design Decision 7; conductor track `go-function-presence_20261210`, task 23.2

## Context

Req 6.13, reworded on 2026-12-10, asks the pull request's scan to report for every Go binary which of an advisory's vulnerable functions are compiled in, as a copy of their own or as an inlined copy, and to report as not measured what it cannot read that way. govulncheck v1.6.0, the pin, reads that only from a binary that keeps its symbol table: without one it reports every function an advisory names. Six of the seven Go binaries in the releases of 2026-12-11 are stripped (hardened-app, the three cert-manager images, grafana's two bundled plugins), and grafana's plugins come stripped from upstream. The track's spec left four questions to the owner, each drafted to a recommendation, and phase 1 was to measure each before anything is built.

## What the measurement showed

The record, with every command, table and what was not measured, is [`data/go-function-presence-2026-12-11.md`](../../data/go-function-presence-2026-12-11.md).

| Question | Measured |
|---|---|
| Is the address govulncheck needs found without the symbol table? | Yes, in all ten Go binaries of today's releases and the superseded grafana 13.1.7 build. Where a symbol table exists it names the same address (both grafana servers), and for one program built by go1.25.14, go1.26.11, go1.27.3 and go1.27.4 the address found in a stripped copy and in a `-s -w` build equals the one its symbol table names |
| Does govulncheck, unedited, then read the binary precisely? | Yes. With `go:func.*` given back by objcopy, every function in a row it stops reporting is absent from the function table (95 of 95), and every function of a row it still reports is present, 289 of them only as inlined copies on today's binaries. On the two servers, read as shipped, the same holds for 1,201 and 1,592 functions |
| What does it cost? | On the runner: under 0.25 s to find the address in a stripped binary (1.2 s for the reader on the 518 MB server), 6 to 482 ms for objcopy, 0.35 to 0.85 s for govulncheck per stripped binary and 2.5 s for the server |
| Where does the field sit? | At offset 320 of the runtime's module record from go1.20 to go1.26, 344 from go1.27 (`runtime/symtab.go`; measured on go1.25.14, go1.26.6, go1.26.11, go1.27.3, go1.27.4) |
| Can advisories Go's database lacks be read the same way? | Yes. Four OSV records of our own (identifiers `DHC-…`), index files generated in the run, read alone or merged into Go's database (`vuln.go.dev/vulndb.zip`) in one run; on grafana 13.1.7 they give the answers of the four log entries |
| Do the six statements read the same? | Yes, function by function on the build their entries measured |

## Decision

1. **A stripped binary is given back its one symbol, and govulncheck reads it unedited** (open question 1, as drafted).
   - The step is a command of the `triage/rescan` module, standard library only (`debug/buildinfo`, `debug/elf`). For a binary without a symbol table it reads the Go version, finds the runtime's module record by the address of the function table, checks that the record's next field points inside the function table, reads the field at the offset its release uses and prints the address. The workflow gives the symbol back with `objcopy --add-symbol 'go:func.*=<address>,global'` in place, on the exported copy of the image the scan already reads, and runs the pinned govulncheck on it. A binary that keeps its symbol table is read as it is.
   - The offsets are a table of Go minor releases: go1.20 to go1.26 at 320, go1.27 at 344. A binary of a release the table does not hold, or whose check fails, is reported as not measured and fails the evidence gate naming the binary and its Go version (FR-3).
   - The step's suite proves each release in the table by building one program with that release in the test, through `GOTOOLCHAIN` (about 3 s per release on the runner, checked against the Go checksum database), and requires the address found in the stripped build to equal the one the unstripped build names. No binary is committed.
   - Not taken: a reader carried from golang.org/x/vuln (the same answers, but carried code, a licence notice and a checksum criterion for it); a decoder of Go's format of our own (the most code of our own); keeping the symbol table in our builds (grafana's plugins would stay unmeasured).
2. **An advisory Go's database lacks is an OSV record under `triage/go-advisories/`, merged into Go's database for one govulncheck run** (open question 2, as drafted, with the merge chosen over two runs).
   - A record's identifier is `DHC-<year>-<number>` after its CVE, its aliases the CVE and the GHSA, its module and ranges those of the advisory, its functions those the fix changes and the entry points the advisory names, and its details name the fix commit (Req 6.69).
   - The index files are generated in the run, not committed. One run with both sources gives the report one list to read; two runs would leave the report to join them.
   - Not settled here: an advisory whose fix changes no function of its module. CVE-2026-100352's fix only moves a dependency, and its library's fix changes declarations, not a function. How govulncheck reports a record that names a package without functions is measured in phase 3, before such a record is written; until then such an advisory counts as one without a function list (Req 6.16).
   - Not taken: a plain list per advisory turned into a database by a script; a line in the log entry read by the report.
3. **No machine comparison of a statement with the report in this track** (open question 3, as drafted). Review holds Req 6.14, now with an exact table in front of it; the question is put again once the report has run on real pull requests.
4. **govulncheck stays the source of Go's advisories and their functions** (open question 4, as drafted). The runners reach `vuln.go.dev`, and the merge of decision 2 reads Go's database from the same host. That this address is not declared under `feeds` (Req 7.13) stays named in the track's spec as outside its scope.

## Consequences

- On the next pull request that builds cert-manager, the webhook's and the controller's row for GO-2026-6975 reads "package present, functions absent" where it reads "symbol" today, and hardened-app's table changes in five of its six rows.
- A new Go minor release reaches the catalogue as "not measured" on the pull requests of the images built by it, red at the evidence gate by name, until the table gains the release with its test case. Example: go1.28.0 in a cert-manager bump.
- The scan reads a copy of each stripped binary rewritten by objcopy, a few kilobytes smaller; the image is not changed.
- Phases 2 to 5 build on this: the step test-first (phase 2), the records (phase 3), the report and the workflow (phase 4), the triage texts (phase 5).

## Not decided here

- A call-site read (`go tool objdump`) on a stripped binary: not measured, and no statement needs one today.
- arm64 binaries: the step runs on linux/amd64, as the scan does.
- Output file names that could collide in the scan's `gv/` folder: today's paths are distinct; phase 4 writes the step that names them.

## Amendment (2026-12-14): where the address may lie, found while building the step

Phase 2 built decision 1 as `triage/rescan/cmd/gofunc-address` (task 23.3). Three points are sharper than the decision's text; none changes what it decided.

1. **The table holds two values per Go minor: the offset and the section the address must lie in.** `.rodata` for go1.20 to go1.25, `.gopclntab` for go1.26 and go1.27, measured for all eight minors (spike run 49299227312; section 9 of the [note](../../data/go-function-presence-2026-12-11.md)). The plan's check "outside the function table" would have refused every go1.25 binary. The section matters most for a stripped binary, where no symbol table can contradict a wrong field: on go1.26.11 the fields at 312 and 336 point into `.rodata`, on go1.27.5 those at 336 and 360, close enough to the right one for a wrong offset to look right.
2. **The record is always read, also in a binary that keeps its symbol table.** There the symbol table is the control: another address in it is a refusal naming both. More than one place that looks like the module record is a refusal too, never the first one found.
3. **The suite compares builds made with `-trimpath`.** Without it the recorded linker flags can move the address between the kept and the stripped build.
4. **A Go binary for another processor than amd64 is refused by name.** "Not decided here" named arm64 as unmeasured. The review of phase 2 found the right address on six further 64-bit processors, but the step runs on linux/amd64 images only, and the suite holds nothing for the others.

## Amendment (2026-12-15): which advisories get an entry, and how its names are held

Phase 3 built decision 2 (task 23.4). Three points of it change; the merge into Go's database for one run stands.

1. **An entry is written only while Go's entry is missing or names no function, and the first one is openfga's.** The four kin-openapi advisories this ADR named were in Go's database since 2026-11-05 (the note, section 10). Counted over the 36 Go advisories of this repository's cve issues, 15 had no function list on the day the issue was filed. The merge (`scripts/go-advisories-db.sh`) leaves an entry out with a notice once Go's entry for one of its aliases names a function.
2. **The identifier is `x_DHC-<year>-<number>`.** The OSV schema (v1.9.3) refuses `DHC-` and reserves the prefix `x_` for a local database; govulncheck reads it.
3. **Every name is checked against the module's source.** govulncheck reads a function its package lacks as absent, without a word. Each entry names the version it was read at (`functions_read_at`, inside the affected range), and `triage/rescan/cmd/advisory-functions` checks every name in that version's source in validate. Whether the names are the ones the fix changes is read at review, against the fix.

## Amendment (2026-12-15, the owner's option A): two lookups instead of one merged database

Phase 4 wired decision 2 into the build (task 23.5). Merging the folder into Go's database means the build downloads that database itself, and Req 7.13 then asks for its address as a declared feed: a new entry of the policy file, its schema, its lint and a row of the trust table. Two lookups need none of that.

1. **govulncheck asks its own database, as before, and the folder is a database of its own.** `scripts/go-advisories-db.sh` writes the folder into an empty directory; the build's scan runs `govulncheck -mode=binary` once without `-db` and once with `-db file://<that directory>` on each binary's extract, and the report reads both streams as one. The address of Go's database stays govulncheck's own, written nowhere in this repository.
2. **The report joins by alias.** Where Go's entry names no function and the folder's entry shares an alias, the row is the folder's; where Go's entry names functions, the row is Go's and names the folder's file to delete (`scripts/go-function-report.sh`, Req 6.69). The merge's own rule for leaving an entry out is not reached in the build, since Go's entries are not in that directory.
3. **What it costs:** one more govulncheck run per binary on its extract, 0.6 s on grafana's server (measured 2026-12-15).

## Amendment (2026-12-24): arm64 is read, each pair of Go release and processor behind its own build

Point 4 of the amendment of 2026-12-14 refused every processor but amd64, because the suite held nothing for the others. Task 27.2 (conductor track `arm64-function-read_20261224`; Req 6.13, 6.16, on the way to Req 6.73) gives the suite arm64. Decision 1 stands as it is.

1. **The table is keyed by the pair of Go minor release and processor.** It holds sixteen entries: go1.20 to go1.27, each for amd64 and for arm64. A binary whose pair has no entry is refused in one line that names the processor, with the release as in every refusal, for example `built by "go1.27.5": this command does not know the module record of that Go release for EM_RISCV`. The separate check of the processor is gone, and so is the separate refusal of an unknown release.
2. **Every arm64 entry was measured, not copied from amd64.** For each release an arm64 program was built with its symbol table, and the address `go tool nm` lists for `go:func.*` was looked up in the module record. Each showed one record, the address at one offset only, and that address inside one section.

   | Go release | Section that holds the module record | Offset of the address in it | Section the address lies in |
   | --- | --- | --- | --- |
   | go1.20.14, go1.21.13, go1.22.12, go1.23.12, go1.24.13, go1.25.14 | `.noptrdata` | 320 | `.rodata` |
   | go1.26.11 | `.go.module` | 320 | `.gopclntab` |
   | go1.27.5 | `.go.module` | 344 | `.gopclntab` |

   Offset and section are those of amd64 for all eight releases. Each pair is written out all the same: the next release may differ between processors, and an inherited entry would look like a measured one.
3. **The suite builds a program for every pair** (`builtHere` in the test file), with its symbol table and stripped, and holds the stripped build to the address the other one names. Go builds the arm64 programs on the amd64 machine (`GOARCH=arm64`), so the suite needs no arm64 runner. The table's own test fails for an entry without a build and for a build without an entry, also under `-short`. Each arm64 case was seen failing first: refused, after its program was built and its address named.
4. **A position-independent arm64 build of go1.27 is read like amd64's.** Its module record holds the addresses in the file. The case passed at once, so it was seen failing another way: with the entry taken out of the table, both builds were refused.
5. **riscv64 and 386 are the suite's refused processors.** On a 64-bit processor such as riscv64 the address may well be right (point 4 of the amendment of 2026-12-14), and it is refused all the same, because no build stands behind it.
6. **Seen on the way:** on arm64, go1.20 and go1.21 place `.gopclntab` lower in the stripped build than in the unstripped one. `.rodata` and `go:func.*` do not move, so the address agrees. From go1.22 the two builds are laid out alike.

What this does not show:

- The suite's programs are tiny and built here. A binary stripped by its upstream, as grafana's two plugins are, is first read in task 27.3, on the published arm64 image, with grafana's server as the control.
- The step still runs on a pull request's linux/amd64 build alone, and `objcopy` on the amd64 runner opens no arm64 file. Task 27.3 reads each published platform manifest on a runner of its processor.
