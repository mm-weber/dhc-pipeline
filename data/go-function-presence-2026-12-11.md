# Go binaries measured for their vulnerable functions, stripped or not (2026-12-11)

Phase 1 of conductor track `go-function-presence_20261210` (task 23.2), the owner's go of 2026-12-11. What every later phase of the track rests on, measured before anything is built. The decisions it settles are in [ADR 0007](../docs/decisions/0007-go-function-presence.md).

**Where it ran.** Locally, offline: the reader below, in `alpine:latest` containers started with `--network none`, on binaries exported from images pulled by digest from ghcr.io. In GitHub Actions: everything that needs Go's vulnerability database (`vuln.go.dev` is outside the devcontainer's allowlist) or a Go toolchain download, on branch `f67-spike`, which is never merged and has no pull request. Its workflow is `.github/workflows/f67-spike.yml` on that branch; each result was posted as a check run on the branch's commit, because the hosts of a run's logs and artifacts are not reachable from the devcontainer. The raw check-run texts of the final run and the local outputs are in [`go-function-presence-2026-12-11/`](./go-function-presence-2026-12-11/SHA256SUMS), with checksums.

| Spike run | Commit on `f67-spike` | What it added |
|---|---|---|
| 48742388964 | 034b28b | the measurement: govulncheck as shipped and given its symbol back, the control per Go release, the local database |
| 48743145242 | 518eb87 | every function of a row still at symbol level, looked up in the function table |
| 48743809808 | 9367861 | the same as counts, so the servers' rows fit a check run |
| 48744802479 | a42bd96 | methods looked up under both receiver spellings (the detour below); **the run every table here comes from** |

**Detour, runs 2 and 3.** govulncheck's JSON names a method's receiver without its pointer marker, and the check composed `net/http.Client.Do` where the function table holds `net/http.(*Client).Do`. Every method then read as absent. Run 4 looks each method up under both spellings. govulncheck's own answers did not change between the four runs; only this check of them did.

**Tools.** govulncheck v1.6.0, built by `go install golang.org/x/vuln/cmd/govulncheck@v1.6.0` (the pin of `build.yml`), run as `govulncheck -mode=binary -format json <binary>`. GNU objcopy 2.42 on the runner (ubuntu-24.04) and 2.40 in the devcontainer. go1.26.11, the runner's, for the tools, and each toolchain named below through `GOTOOLCHAIN`. The reader is scratch code: `spike/f67/probe/` on branch `f67-spike` (its `gosym/` is a copy of golang.org/x/vuln v1.6.0 `internal/gosym`, BSD-3-Clause, LICENSE beside it), built locally with go1.25.7 (sha256 `f162dbbe…`) and on the runner with go1.26.11 (`a99838e1…`). For a binary it prints the Go version, whether a symbol table is there, the address of `go:func.*` the symbol table names (route A), the address found without the symbol table (route B: the runtime's module record, found by scanning the writable data sections for the function table's address and checking that the next field points inside the function table, then the field at the offset the Go release uses), and, for a list of names, whether each function is in the function table as a copy of its own, only as an inlined copy, or absent.

## 1. The releases of 2026-12-11 (task 1.1)

| Release (ghcr.io/mm-weber/dhc/…) | Index digest | Go binaries (`scripts/go-candidates.sh`, then `go version`) |
|---|---|---|
| `hardened-app:0.1.1-alpine3.23` | `sha256:dbdd4659da29dfc1c65950042ebdd068855c54a94f2582b402b4d278425fb359` | `usr/local/bin/hardened-app` |
| `cert-manager-controller:1.21.3-alpine3.23` | `sha256:ab837f5f17c2425d7f72d007320e6136d8d281b4df8bd8b75c67c64bd6829c8e` | `usr/local/bin/cert-manager-controller` |
| `cert-manager-webhook:1.21.3-alpine3.23` | `sha256:9a625e9e2313607eef00f7d7f0e8922a12ef86f4ee6485e09f348ed98792f1b5` | `usr/local/bin/cert-manager-webhook` |
| `cert-manager-cainjector:1.21.3-alpine3.23` | `sha256:7b40556a60db63e4af2c42370bf46f09726baf126c07f8ef247d92302d4d9c64` | `usr/local/bin/cert-manager-cainjector` |
| `grafana:13.1.11-alpine3.23` | `sha256:b6974949418cbd4c8dc2a8178fd9449a8072ce3ba050ad7c1b5d384eef9b3991` | `usr/share/grafana/bin/grafana` and the two bundled plugins |
| grafana 13.1.7, superseded (the build the six statements measured) | `sha256:89c5680a868b990730826592200e1273ea265882acc17823998e3dfc5cd9ffb9`, amd64 `sha256:e4f626e9943574b97a6bd05852aaf9a2c82115d0817a63f95b55cdf504bf655d` | the same three |

The 13.1.7 digests are written in full nowhere in the repository; they were read from the cosign tags `sha256-<hex>.sig` and `.att` beside them. The tag `13.1.7-alpine3.23` itself has moved since to a nightly rebuild (`sha256:617c90bf…`).

Each binary, linux/amd64 (run 48744802479; the local run gave the same addresses):

| Binary | Go | Symbol table | Address found without it | Address the symbol table names |
|---|---|---|---|---|
| hardened-app | go1.27.4 | stripped | `0x8665b0` | |
| cert-manager-controller | go1.27.4 | stripped | `0x448f028` | |
| cert-manager-webhook | go1.27.4 | stripped | `0x36707e0` | |
| cert-manager-cainjector | go1.27.4 | stripped | `0x1e9d518` | |
| grafana 13.1.11 server | go1.26.11 | kept | `0x13f4bff0` | `0x13f4bff0` (offset 320) |
| grafana 13.1.11 zipkin plugin | go1.27.3 | stripped | `0x19dce28` | |
| grafana 13.1.11 elasticsearch plugin | go1.27.3 | stripped | `0x2115950` | |
| grafana 13.1.7 server | go1.26.6 | kept | `0x13e68460` | `0x13e68460` (offset 320) |
| grafana 13.1.7 zipkin plugin | go1.26.7 | stripped | `0x1c06570` | |
| grafana 13.1.7 elasticsearch plugin | go1.26.7 | stripped | `0x231eac0` | |

In every binary the address lies in `.gopclntab`, and the inline records read from it without an error. Six of today's seven binaries are stripped; only grafana's server keeps its symbol table.

## 2. govulncheck with Go's database, as shipped and with the symbol given back (task 1.2)

The symbol was given back with `objcopy --add-symbol 'go:func.*=<address>,global' <in> <out>`; a binary that keeps its symbol table was read as it is. For each row that changed, every function the shipped run named was looked up in the function table; for each row at symbol level afterwards, every function it names.

| Binary | Advisories | As shipped | Given back | Rows that changed | Their functions in the table | Functions of rows still at symbol level |
|---|---|---|---|---|---|---|
| hardened-app | 6 | 6 symbol | 1 symbol, 4 package, 1 module | GO-2026-7037, -7039, -7049, -7051 to package; -7038 to module | 45 of 45 absent | 26 own copy, 3 inlined only, 0 absent |
| cert-manager-controller | 8 | 8 symbol | 7 symbol, 1 package | GO-2026-6975 to package | 2 of 2 absent | 91 own copy, 2 inlined only, 0 absent |
| cert-manager-webhook | 8 | 8 symbol | 7 symbol, 1 package | GO-2026-6975 to package | 2 of 2 absent | 89 own copy, 3 inlined only, 0 absent |
| cert-manager-cainjector | 8 | 8 symbol | 6 symbol, 1 package, 1 module | GO-2026-6974 to package; -6975 to module | 7 of 7 absent | 58 own copy, 12 inlined only, 0 absent |
| grafana 13.1.11 server | 10 | 6 symbol, 4 module | as shipped (symbol table) | none | | 942 own copy, 259 inlined only, 0 absent; 71 generic instantiations not compared |
| grafana 13.1.11 zipkin plugin | 7 | 7 symbol | 7 symbol | none | | 174 own copy, 4 inlined only, 0 absent |
| grafana 13.1.11 elasticsearch plugin | 7 | 7 symbol | 7 symbol | none | | 176 own copy, 6 inlined only, 0 absent |
| grafana 13.1.7 server | 42 | 32 symbol, 2 package, 8 module | as shipped (symbol table) | none | | 1,328 own copy, 264 inlined only, 0 absent; 83 generic not compared |
| grafana 13.1.7 zipkin plugin | 25 | 25 symbol | 21 symbol, 1 package, 3 module | GO-2026-6609 to package; -6860, -6866, -7038 to module | 16 of 16 absent | 248 own copy, 2 inlined only, 0 absent |
| grafana 13.1.7 elasticsearch plugin | 26 | 26 symbol | 21 symbol, 1 package, 4 module | GO-2026-6609 to package; -5932, -6860, -6866, -7038 to module | 23 of 23 absent | 250 own copy, 4 inlined only, 0 absent |

**What this shows.**
- As shipped, every advisory on a stripped binary reads "symbol", whatever the binary holds: govulncheck v1.6.0 substitutes every function the advisory names when the symbol table is missing (`internal/vulncheck/binary.go`, read on 2026-12-10).
- Given the one symbol back, govulncheck answers exactly what the function table says, in both directions: 95 functions it stopped reporting are absent, and every function it still reports is present. On the two servers, which keep their symbol table, the same holds as shipped.
- The inlined copies count: on today's seven binaries 289 of the functions still reported exist only as inlined copies, 259 of them in the server. A read of the function table alone would call them absent.
- Generic instantiations (their names carry type parameters) were not compared by name: 71 on today's server, 83 on 13.1.7's.

## 3. Time and disk on the runner (task 1.3)

Run 48744802479, ubuntu-24.04, one run each, wall time:

| Binary | Size | Find the address | Give back to a copy | Give back in place | govulncheck as shipped | given back |
|---|---|---|---|---|---|---|
| hardened-app | 5.8 MB | 23 ms | 6 ms | 10 ms | 365 ms | 407 ms |
| cert-manager-controller | 82.4 MB | 232 ms | 72 ms | 482 ms | 546 ms | 843 ms |
| cert-manager-webhook | 64.1 MB | 175 ms | 52 ms | 326 ms | 393 ms | 599 ms |
| cert-manager-cainjector | 34.8 MB | 100 ms | 28 ms | 77 ms | 355 ms | 535 ms |
| grafana 13.1.11 server | 518.1 MB | 1,166 ms | | | 2,482 ms | |
| grafana 13.1.11 zipkin plugin | 28.2 MB | 89 ms | 22 ms | 39 ms | 429 ms | 434 ms |
| grafana 13.1.11 elasticsearch plugin | 37.7 MB | 115 ms | 30 ms | 121 ms | 496 ms | 516 ms |

The finding of the address is the reader's full run, inline records included; the step itself reads one field. The copy objcopy writes is 216 to 2,762 bytes smaller than the binary it read (it drops alignment padding); only the copy is scanned, the image is not changed. Giving the symbol back to a second copy costs the binary's size again on disk (82.4 MB for the controller); giving it back in place costs no second copy and the time above.

## 4. Go releases and the field's offset (task 1.4)

- **Releases in today's images:** go1.26.11 (grafana's server), go1.27.3 (grafana's plugins), go1.27.4 (hardened-app, cert-manager). In the superseded 13.1.7: go1.26.6 and go1.26.7.
- **Pinned toolchains:** `toolchain go1.25.14` in `triage/rescan/go.mod`, `toolchain go1.26.11` in `test/go.mod`.
- **The source:** `src/runtime/symtab.go` at go1.26.11 has `gofunc` as the 23rd line of `moduledata`; at go1.27.4 `types, typedesclen, etypes` and `itaboffset, itabsize` come before it, which moves it from offset 320 to 344 (read through the GitHub API on 2026-12-11; go1.25.7 and go1.27.0 were read on 2026-12-10).
- **The control:** one small program (`spike/f67/ctl`, `net/http` and `strings`), built by each release with `GOTOOLCHAIN=<release> go build`, once as is and once with `-ldflags='-s -w'`, plus an `objcopy --strip-all` copy of the first:

| Release | Toolchain download on the runner | Offset in the symbol table | Address the symbol table names | Found in the stripped copy | Found in the `-s -w` build |
|---|---|---|---|---|---|
| go1.25.14 | 3,033 ms | 320 | `0x713140` | `0x713140` | `0x713140` |
| go1.26.11 | 3 ms (already there) | 320 | `0x8e6a50` | `0x8e6a50` | `0x8e6a50` |
| go1.27.3 | 3,155 ms | 344 | `0x86f5a0` | `0x86f5a0` | `0x86f5a0` |
| go1.27.4 | 3,568 ms | 344 | `0x86f5d8` | `0x86f5d8` | `0x86f5d8` |

In the go1.25.14 `-s -w` build the address lies in `.rodata`, not `.gopclntab`; it is found all the same.

- **How the step's suite proves a release:** by building its program with that release in the test, through `GOTOOLCHAIN`. Measured cost: about 3 seconds per release on the runner; the go command checks the toolchain it downloads against the Go checksum database, and the repository carries no binary. The alternative, small binaries committed per release, needs no network in the test but puts binaries in the tree and needs a person to build each new one. The choice is recorded in ADR 0007.

Locally the toolchains could not be fetched: Docker Hub's download host and the Go proxy were unreachable from the devcontainer on 2026-12-11, so the control ran in Actions only.

## 5. The local database (task 1.5)

The four kin-openapi advisories Go's database lacks (golang/vulndb#6769, #6795, #6800 and #6804, all open on 2026-12-11), written as OSV records from their fixes (`spike/f67/osv/` on the spike branch). govulncheck v1.6.0 reads a folder holding `ID/<id>.json` and `index/db.json`, `index/modules.json`, `index/vulns.json`; the three index files were generated in the run with `jq` from the records, and identifiers outside Go's `GO-` scheme (`DHC-2026-100349` and so on) were accepted.

| Advisory | Fix | Package and functions in the record |
|---|---|---|
| CVE-2026-100349, GHSA-74vm-87hj-r66f, fixed 0.146.0 | f5441d6 | `openapi3filter`: `decodeStyledParameter` (the fix), `ValidateResponse` (the advisory) |
| CVE-2026-100351, GHSA-23vg-4cjm-66q5, 0.144.0 to 0.147.0 | eda80e2 | `openapi3filter`: `ValidationHandler.before`, `ValidationHandler.validateRequest` (the fix), `ValidationHandler.Middleware` (the advisory) |
| CVE-2026-100352, GHSA-rj39-cv6w-8wv7, fixed 0.148.0 | 4487f19 | `openapi3`: `jsonSchemaValidator.validate`, **taken from the log entry, not the fix** |
| CVE-2026-100353, GHSA-vrcc-3ch7-hppw, 0.136.0 to 0.149.0 | 9814d1f | `openapi3filter`: `urlValuesDecoder.DecodeArray`, `buildResObj` |

**CVE-2026-100352's fix changes no function of kin-openapi.** It moves `github.com/santhosh-tekuri/jsonschema/v6` from v6.0.2 to v6.0.3, and the NaN and Inf check in that library (its commit cfca0e3) changes declarations in `schema.go`, not a function body. No function list can be derived from the fix itself.

| Run | grafana 13.1.7 server (kin-openapi v0.144.0, jsonschema v6.0.2) | grafana 13.1.11 server (v0.151.0, v6.0.3) |
|---|---|---|
| The four records alone (`-db file://…`), 1.7 s | 100349, 100351, 100353: module (no listed package in the binary); 100352: symbol (`jsonSchemaValidator.validate`) | no finding |
| Merged into Go's database, one run, 1.8 s | the same four, and Go's 42: 46 | Go's 10 |

Go's database as one file, `https://vuln.go.dev/vulndb.zip`, downloaded in 116 ms on the runner. The merge copies the records into its `ID/` and appends them to `index/modules.json` and `index/vulns.json` (`spike/f67/localdb.sh`).

## 6. The six statements read with the reader (task 1.6)

On the grafana 13.1.7 build the entries measured (amd64 `sha256:e4f626e9…`), locally, offline (`six-runs.txt`; names in `names-six.txt`):

| Statement | Functions read | In the server | In both plugins | The entry's answer | Agree |
|---|---|---|---|---|---|
| CVE-2026-100351 (LOG 2026-10-21) | the fix's two, the advisory's `Middleware`, `ServeHTTP`, `Load`, `ValidateRequest`, `NewValidator`, `routers/legacy` `NewRouter` and `FindRoute`, `routers/gorillamux.NewRouter` | all 10 absent | absent | every entry point absent, no symbol of the package | yes |
| CVE-2026-100353 (LOG 2026-10-21) | `urlValuesDecoder.DecodeArray`, `buildResObj` | absent | absent | the package absent | yes |
| CVE-2026-100349 (LOG 2026-10-21) | `decodeStyledParameter`, `ValidateResponse` | absent | absent | the package absent | yes |
| CVE-2026-100352 (LOG 2026-10-23) | `openapi3.(*jsonSchemaValidator).validate`, `validateExampleValue.EnableJSONSchema2020.func4`, `(*T).Validate`, `(*Schema).VisitJSON`, jsonschema/v6 `(*Schema).Validate` and `(*validator).validate` | all present, own copies | absent | present; the 2020-12 validator is never selected (no caller of the closure's path) | yes |
| CVE-2026-84445 (LOG 2026-09-18) | `google.golang.org/grpc/xds.NewGRPCServer` | absent | absent | no binary builds an xDS server (`NewGRPCServer` 0, measured on 13.1.5) | yes |
| CVE-2026-42151 (LOG 2026-12-02, its evidence kind) | none: structural (`Evidence kind (CVE-2026-42151): structural`) | | | | named as structural |

Control: `openapi3.(*Schema).visitJSONArray` present in the server, absent in the plugins, as the entries' controls were. Read the same way, grafana 13.1.11's server gives the same answers for these functions.

## 7. The readings' "Unsure" lists

From `readings/code-and-tests.txt`:
- **Inlined functions:** the standard library's `debug/gosym` does not read inline records; golang.org/x/vuln carries a reader of its own (`internal/gosym`, `additions.go`), which the reader here copies. Answered: section 2 counts the inlined copies.
- **The vulnerable-function list as a feed:** still open. govulncheck reads `vuln.go.dev` by default, an address not declared under `feeds` in `catalogue-policy.yaml` (Req 7.13); a merged database would fetch `vulndb.zip` from the same host. Out of this track's scope, named in its spec.
- **Licence of borrowed code:** x/vuln's `internal/gosym` is BSD-3-Clause, its LICENSE kept beside the copy in the scratch reader. The route the ADR takes ships no copied code.
- **Placing the reader in `test/`:** answered in ADR 0007 (decision 1: the step is a command of the `triage/rescan` module).
- **Output file name collisions in `gv/`:** not measured here; the shipped binaries' paths do not collide today (seven distinct names). Left for phase 4, which writes the step.
- **Line-number drift:** not a measurement; left to the documents of phase 5.

From `readings/documents.txt`:
- **Commit c8c1290:** the track was written on it and merged as dcff24c on 2026-12-10.
- **JSON form of a substitution:** answered. On every stripped binary every finding carries a function in `trace[0]` as shipped (section 2, "As shipped").
- **Caller reads on stripped binaries:** not measured here (`go tool objdump` on a stripped binary). Open; it bears on a call-site basis for a stripped binary, which no statement needs today.
- **Inlined copies in the 2026-10-13 plugin reads:** answered for the functions of the six statements: absent including inlined copies on the 13.1.7 plugins (section 6).
- **The 2026-07-30 tempo retraction, whether 13.1.1 kept its symbol table:** not measured. Open; it changes no decision here.
- **Ledger row 6.14 and #28:** not traced. Open, outside this measurement.
- **"Every known symbol":** answered. It is every function the advisory names (section 2, "As shipped").
- **Later grafana bundles:** answered. 13.1.11's two plugins are stripped (go1.27.3).
- **`workflow.md` trailer lines, the parts not read, the word "reachability":** not measurements; left to phase 5's texts.

## 8. Not measured

- arm64 binaries: every read is linux/amd64, where the step runs.
- A Go release newer than go1.27.4.
- `go tool objdump` on a stripped binary.
- A positive control with a constructed advisory on today's binaries (done on 2026-12-10 on three older ones; today the servers' 1,201 and 1,592 present functions serve as the control).
- The runner's time for a second run of the same binary (each number above is one run).

## 9. Added on 2026-12-14: every Go minor of the table, and two facts corrected

Before phase 2 built the step, spike run 49299227312 (commit 7467028 on `f67-spike`) repeated the control of section 4 for one release of every minor that ADR 0007's table names; section 4 had measured go1.25, go1.26 and go1.27 only. Built with `-trimpath` and without cgo; raw text in `go-function-presence-2026-12-11/spike-run-49299227312/`.

| Release | Offset in the symbol table | Address the symbol table names | Found in the stripped copy | Found in the `-s -w` build | Section it lies in |
|---|---|---|---|---|---|
| go1.20.14 | 320 | `0x6b1380` | `0x6b1380` | `0x6b1380` | `.rodata` |
| go1.21.13 | 320 | `0x6a7720` | `0x6a7720` | `0x6a7720` | `.rodata` |
| go1.22.12 | 320 | `0x6bcea0` | `0x6bcea0` | `0x6bcea0` | `.rodata` |
| go1.23.12 | 320 | `0x6ed440` | `0x6ed440` | `0x6ed440` | `.rodata` |
| go1.24.13 | 320 | `0x70d950` | `0x70d950` | `0x70d950` | `.rodata` |
| go1.25.14 | 320 | `0x713140` | `0x713140` | `0x713140` | `.rodata` |
| go1.26.11 | 320 | `0x8e6af0` | `0x8e6af0` | `0x8e6af0` | `.gopclntab` |
| go1.27.5 | 344 | `0x8727e0` | `0x8727e0` | `0x8727e0` | `.gopclntab` |

- **Where the address lies depends on the release:** in `.rodata` up to go1.25, in the function table `.gopclntab` from go1.26. Section 4 noted it for one go1.25 build and section 1 only for the binaries of go1.26 and go1.27.
- **A kept and a stripped build are laid out alike only with `-trimpath`.** Without it the go command records the `-ldflags` text in the binary, which can move what follows: a program of one line built by go1.27.5 names `0x4f2798` when kept and has the address at `0x4f27b8` when built with `-s -w`. The control of section 4 was built with `-trimpath`, so its numbers stand; a comparison without it would not.
- **A position-independent build** (`-buildmode=pie`) keeps its function table in `.data.rel.ro.gopclntab` up to go1.25, where the step finds no `.gopclntab` and refuses by name. From go1.26 the section is `.gopclntab` there too, and the address found is the one the symbol table names (go1.26.11 and go1.27.5, Go's own linker). No binary of the catalogue is built so.
- **govulncheck v1.11.0** (offered by Renovate's #509, seen on 2026-12-14) reads a stripped binary as v1.6.0 and v1.10.0 do: `internal/vulncheck/binary.go`, `internal/buildinfo/additions_scan.go`, `internal/buildinfo/additions_buildinfo.go` and `internal/gosym/additions.go` are the same files, byte for byte, at the three tags.

## 10. Added on 2026-12-15: two statements of section 5 corrected

Phase 3 started from section 5 and found two of its statements wrong. Its measurements stand; what was said about them does not.

- **Go's database held the four kin-openapi advisories when section 5 was written.** It says the four are advisories "Go's database lacks", read from golang/vulndb#6769, #6795, #6800 and #6804 being open. They were added on 2026-11-05 as GO-2026-6769, -6795, -6800 and -6804 (golang/vulndb commit 61405c1e, "data/reports: add 10 reports"), GO-2026-6795 without a function until its review on 2026-12-09 (f0b82c42). The final run 48744802479 of section 2 shows them: `go-function-presence-2026-12-11/spike-run-48744802479/f67_bin_grafana-1317_grafana.json` names all four. An issue of golang/vulndb stays open after its report is added.
- **The functions of three records were the ones git names above a change, not the changed ones.** `git diff` prints, in each hunk header, the function the hunk's context starts in, which can be the function before the change. Fix f5441d6 changes `decodeValue`, not `decodeStyledParameter`; fix eda80e2 changes `ValidationHandler.validateRequest` and adds `checkEncodedPathSeparator`, not `ValidationHandler.before`; fix 9814d1f changes `urlValuesDecoder.parseArray` and `buildResObj`, not `urlValuesDecoder.DecodeArray`. The log entries of 2026-10-21 and the published statements name the changed ones. The answers of section 5 hold: none of these functions, and no other function of `openapi3filter`, is in the 13.1.7 server.

What phase 3 measured instead, with govulncheck v1.6.0 built from its tag and Go's database rebuilt from golang/vulndb at e5e5193 (2026-12-11), offline, on the 13.1.11 server of section 1:

| Measured | Result |
|---|---|
| The 36 Go advisories of this repository's cve issues, by the day each issue was filed | 21 with a function list in Go's database that day, 11 with one 4 to 134 days later, 4 with none (CVE-2026-42151, -116587, -137181, -85280) |
| GO-2026-7047 (openfga, CVE-2026-137181), which names no function | govulncheck reports 1,353 of the module's functions as found |
| The entry `triage/go-advisories/x_DHC-2026-137181.json`, the seventeen functions fix 9b420733 changes | merged by `scripts/go-advisories-db.sh`; govulncheck names eight of them; `govulncheck -mode=extract` lists all seventeen in the binary; `advisory-functions` finds all seventeen in the v1.18.3 source |
| The same entry with `union` misspelt as `unoin` | govulncheck reports the package and no function, without a word |
| The id `x_DHC-2026-137181` | read by govulncheck; the OSV schema v1.9.3 refuses `DHC-` and reserves `x_` for a local database |

govulncheck names eight of seventeen because, per advisory and package, it drops the unexported functions it found when it also found an exported one (`uniqueVulns`, `internal/vulncheck/witness.go` at v1.6.0). It never drops all of them, so a present function is never reported as absent this way.
