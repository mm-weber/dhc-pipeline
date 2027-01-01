# Track registry

| Symbol | Status |
| --- | --- |
| `[ ]` | pending |
| `[~]` | in progress |
| `[x]` | completed |

## Active tracks

### [~] tool-pins_20270101: The tools that decide a verdict, pinned

**Description:** Python, jq and yq decide what is signed and tagged, and they come with GitHub's machine at whatever version it has that week. The release job even skips a pin this repository already has: it reads YAML with the machine's PyYAML, while a pull request is checked with the pinned one (read on main 2d06e03c; no wrong result is known). The pinned packages, jq, yq and Python are to be installed right after the checkout in the 14 jobs that run this repository's scripts on an Intel machine, each job is to name its Ubuntu version, and each release and rescan is to say which machine image it ran on (Req 7.43 to 7.46 new, 7.5 amended; task group 37). Three open questions put to the owner, each drafted to its recommendation. An image of our own for the jobs is not part of it
**Priority:** medium (no clock; no wrong result is known)
**Folder:** [./tracks/tool-pins_20270101/](./tracks/tool-pins_20270101/)

---

### [~] renovate-45_20261231: Renovate 45, and the alerts version 42 brings with it

**Description:** Dependabot lists well over a hundred alerts and nearly all have one cause. Measured on main 866ec919 against GitHub's advisory database: 139 advisories (11 critical) in test/renovate/package-lock.json, all from Renovate 42.68.5 and the packages it brings in, and 1 in test/go.mod. Validator and bot move together to Renovate 45, the two validation jobs that install it to ubuntu-26.04 for its Node version; #637 clears the Go one; what is left is fixed or dismissed with its reason, and a Renovate major is looked at monthly (Req 3.7, 3.14, 3.15, 7.5, 7.6; task group 36, no new criterion). Two open questions put to the owner, each drafted to its recommendation. A custom runner is a track of its own
**Priority:** high (the bot holds write access to this repository and runs every four hours)
**Folder:** [./tracks/renovate-45_20261231/](./tracks/renovate-45_20261231/)

---

### [~] seed-tree_20261230: What a copy carries: a seed without this catalogue's records, and a closing notice for the catalogue that stops

**Description:** Task 12.1 starts the successor "from this repository's cleaned tree", and no file says what is cleaned. Measured on a copy of main 0b15105b written with today's two commands (one image switched on, then renamed to made-up names): its README says it "will be archived soon", its ledger shows 192 of 221 rows as exercised, and it holds 121 log entries, 12 files of VEX statements, one revoked digest and one entry of the removed list, all about images it never published. Each record's treatment in a seed is to be declared in `records-and-fixtures.yaml` (kept as written, started empty or left out), one command is to write a new catalogue's starting tree into a new directory, a job on each pull request is to write such a seed and run validation's checks and suites on it, and a declared closing is to make the README, the security policy, the status issue and the catalogue page of a catalogue that stops say since when and where its successor is (Req 7.36 to 7.42, 9.22, 9.23 and 6.80 new; task group 35). Six open questions put to the owner, each drafted to its recommendation
**Priority:** medium (no clock; task 12.1, the successor's cut, is its first use)
**Folder:** [./tracks/seed-tree_20261230/](./tracks/seed-tree_20261230/)

---

### [x] one-image_20261229: A catalogue of one image passes every check and suite

**Description:** A new catalogue starts with one image switched on (the owner, 2026-12-28), and an adopter removes the example images. Neither tree passes validation today. Measured on main 0eaa8993: with the other six definitions switched off, the suites of lint-policy-schema and lint-probes and the Renovate rule test fail; with them removed, the suite of lint-pins, the Go test of the probe registry and validate's list of four charts fail too. All 27 repository checks pass on both. The six places are to stop depending on the example images, and a job on each pull request is to run validation's checks and suites on both copies (Req 7.24 to 7.26 new; task group 33). Four open questions put to the owner, each drafted to its recommendation
**Priority:** medium (no clock; task 12.1, the successor's cut, starts from such a tree)
**Folder:** [./tracks/one-image_20261229/](./tracks/one-image_20261229/)

### [~] own-identity_20261229: Pull requests that do not pile up: Renovate under an identity of its own, an approval by rule, one merge command, small groups, a checksum command

**Description:** Twenty pull requests of Renovate are open (measured 2026-12-29), ten of them green, none with a review: all were opened with the owner's token, and GitHub lets nobody approve a pull request of their own. A green one waits because `main_sec` asks for a branch that is up to date, and each merge makes every other one stale. The one kind that never waits is merged unreviewed on the administrator's bypass (#566, 2026-12-19, 0 reviews). Four parts: Renovate acts as a GitHub App that bypasses nothing, and a job running `main`'s code approves exactly what Req 3.5 and 3.12 admit after asking each value's origin; a module's go line and its workflow versions move in one pull request, and two groups take the small updates; one command merges the pull requests a maintainer names, one after another, with no bypass; one command prints what a publisher states about a new checksum, and a person records it (Req 3.16 to 3.22 and 7.27 to 7.35 new; task group 34). Fifteen parts after the spec, eleven of them buildable before the App exists. On 2026-12-29 the owner asked for the spec and the seven parts built first (34.2, 34.3, 34.5, 34.7, 34.10, 34.11, 34.12) in one pull request, #624; the other eight (34.4, 34.6, 34.8, 34.9, 34.13 to 34.16) follow as pull requests of their own. Six open questions put to the owner, each drafted to its recommendation
**Priority:** high (20 Renovate pull requests are open, 10 of them green and waiting; every merge Renovate makes today goes past the review rule on the owner's bypass)
**Folder:** [./tracks/own-identity_20261229/](./tracks/own-identity_20261229/)

---

### [x] preflight_20261226: What a copy needs outside its files, declared and checked before its first run

**Description:** A copy of this repository needs things GitHub keeps and no file holds: three secrets of the repository, two environments, one secret of an environment, one deploy key, three rulesets and five settings. Today they stand in prose in the manual and in four register rows, nothing holds that prose to the workflows, and a missing one shows when a run fails on it (rescan run 41748083578 of 2026-11-04, 19 minutes in). The secrets and the environments are to be declared in `catalogue-policy.yaml`'s `workflows` map and held to the workflow files by `scripts/lint-workflow-policy.sh`; one command, run on a person's machine before a copy's first push, is to read what GitHub holds and change nothing, with one line per thing: held, missing, or not read with the permission GitHub's answer names (Req 7.21 to 7.23 new, 7.7 and 7.10 amended; task group 32; step 7 of RFC 0003's proposal)
**Priority:** medium (no clock; task 12.1, the successor's cut, sets these things up once)
**Folder:** [./tracks/preflight_20261226/](./tracks/preflight_20261226/)

---

### [~] seen-versions_20261226: The versions a finding was reported on, kept while its issue is open, so that a silence on one of them is not read as a fix

**Description:** A close is graded `resolved:fixed` when the scanner still reports the finding on the version the issue recorded and on no version found (Req 6.78). An issue records one version per package and its images hold several: #550 records `stdlib` v1.27.4, and grafana also holds go1.26.11 and go1.27.3, both reported on 2026-12-27. If the database stops listing go1.26.11 while grafana keeps it (made up; real for CVE-2026-97050, where 1.26.11 is not listed), the close reads `resolved:fixed` though nobody touched that version. The pipeline will keep, per open cve issue, every package URL its scanner reported the finding on, in one file on the status branch, `seen-versions.json`, filled each day by asking the scanner the documents the close would ask. At the close a version on that record that is still held and no longer reported shows no fix; an entry that does not cover the issue's whole open time shows none either; a record that cannot be read holds the close. A row of the status data, the candidate, does not live until the close: a month's first run leaves 9 of 57 real rows. Measured on a prototype with Trivy 0.77.0 on two real SBOMs (Req 6.79 added, one phrase each of 6.56 and 6.78 reworded; task 26.9). Two open questions for the owner, each drafted to its recommendation.
**Priority:** high (the owner, 2026-12-26: the verdict on an image and its reason are the main value of this project, and a wrong "fixed" is the worst outcome; no wrong live grade is known; five open issues are graded by this when they close)
**Folder:** [./tracks/seen-versions_20261226/](./tracks/seen-versions_20261226/)

---

### [x] seed-positions_20261226: The positions a new catalogue starts with

**Description:** RFC 0003 names three positions a copy of `catalogue-policy.yaml` inherits without their reasons: `release.provenance`, `release.fail_closed` and `consumers.gating`. Decisions already taken answer all three (`required`, off, off), and one value differs from this repository's, so no second file is drafted: each switch's comment is to state the position a new catalogue starts with and its reason, the records of five drills leave the comments for the ledger rows that hold them, and the manual's section for a copy names the provenance mode as the fifth thing a person sets. Three copies of the tree run through every validate step found two test suites that fail where a catalogue turns `consumers.gating` on; each is to set the switch in its own sandbox. No criterion added; two pull requests, the track first (Req 7.7, 7.11, 2.28, 9.19, 9.12, 9.13; task group 31; step 6 of RFC 0003's proposal)
**Priority:** medium (no clock; task 12.1, the successor's cut, reads its policy file's positions)
**Folder:** [./tracks/seed-positions_20261226/](./tracks/seed-positions_20261226/)

---

### [~] notice-and-release-names_20261226: The notice names each advisory, the cve issue names the release

**Description:** Two texts supply-chain-agent reads say less than the pipeline knows. The notice on each Go binary of a published image counts its answers (`6 listed functions present`) and names hand-written advisories alone; it will name every advisory of its report with identifier, aliases and answer, in at most 4,000 bytes, below the 4,096 characters at which GitHub's runner cuts it. The row "Affected images" of a new cve issue names a repository alone; it will name the full release tag too, `ghcr.io/mm-weber/dhc/grafana:13.1.11-alpine3.23` (Req 6.77 added, 6.75 and one phrase of 6.56 reworded; task group 30)
**Priority:** medium (no clock; supply-chain-agent's phase 3 waits for the notice)
**Folder:** [./tracks/notice-and-release-names_20261226/](./tracks/notice-and-release-names_20261226/)

### [~] fix-line_20261226: What shows a fix when a close is graded, the scanner asked about the recorded version and the versions found

**Description:** A close is graded `resolved:fixed` when the SBOMs show the recorded package fixed. The code holds every version found to one fix, chosen by the version recorded when the issue was filed, and compares runs of digits, so it errs both ways: recorded v1.27.4 with the fixes 1.26.12 and 1.27.5 (the record of #546, #548, #549 and #550), an image at go1.26.12 reads "still go1.26.12" and the close is `resolved:absent`; recorded v1.26.11, go1.27.4 counts as bumped and the close is `resolved:fixed`. A first draft compared versions by a stricter rule and stayed wrong in 304 of 367,460 made-up Go module pairs. By the owner's decision of 2026-12-26 no version is compared: the scanner is asked (the control check, Req 6.78). For each platform manifest of the issue's images a generated CycloneDX document holds every occurrence of a recorded package and its control, the same package URL at the recorded version; the scanner reads it with the run's database, with no ignore file and no VEX, at every severity. A package is fixed only when the scanner still reports the finding on every control and on no occurrence, each written in a form the scanner is known to read; known pairs are asked first on every run, and a check that fails holds the close. Measured on 2026-12-26 with Trivy 0.77.0 on generated documents, not on the catalogue's images. One open question, drafted: whether to record every version a finding was reported on, so that a close can say which image changed. Nothing is built yet.
**Priority:** high (the owner, 2026-12-26: the verdict on an image and its reason are the main value of this project; no wrong live grade is known; four open issues record two fixes each and are graded by this check when they close)
**Folder:** [./tracks/fix-line_20261226/](./tracks/fix-line_20261226/)

---

### [x] catalogue-name_20261225: A copy under its own name, renamed by one command

**Description:** `catalogue-policy.yaml` declares the catalogue's two names, its source repository (`mm-weber/dhc-pipeline`) and its registry namespace (`ghcr.io/mm-weber/dhc`), and 54 other files that a tool or a consumer reads repeat one of them, the namespace in four spellings. One command renames a copy in one run and fails by file and line where a former name is left; records of past events, tests' own fixtures, addresses of past events and the names of people stay as written. One lint holds the places nothing held: the policy file's signer identities, provenance expectations and control, and each definition's home address, bug-report address and source annotation (Req 7.18 to 7.20 added; task group 29; step 5 of RFC 0003's proposal)
**Priority:** medium (no clock; task 12.1, the successor's cut, depends on it)
**Completed:** 2026-12-26 (#603 the track and Req 7.18 to 7.20; #605 the lint and the record of drill #606; #610 the rename command, its list and the record of drill #609; both drills were closed without a merge)
**Folder:** [./tracks/catalogue-name_20261225/](./tracks/catalogue-name_20261225/)

---

### [~] issue-body-size_20261225: A cve issue's body within GitHub's limit, and a refused issue that stops nothing

**Description:** The row "Affected images" of a new cve issue names every platform manifest in full (#547: five images as ten manifests, that cell 1,118 of the body's 1,896 characters) and passes the 65,536 characters GitHub documents for a body at about 285 images under one finding; and the filing step stops at the first issue that fails, so the later ones of that day are not filed, and again the next day. The lifecycle reads the row back for the repository names alone, so the row names each repository once, sorted, without tag or digest (1,000 images: 46,596 characters, the same grade); the whole body is held to 60,000 bytes, the names that do not fit counted in a second row (measured on a scratch prototype: 1,290 of 1,500 names in 59,974 bytes); a cut list that closes on absence is graded `resolved:absent` with its reason; `scripts/file-cve-issues.sh`, with a suite and a stub `gh`, files the set, each body by file, a refused issue named by its finding's id and the others still filed (task 26.6; the owner's choice of 2026-12-25, option B; Req 6.3 and 6.56 reworded, 6.75 and 6.76 added). Specified; nothing is built yet
**Priority:** medium (no clock: seven definitions today, the first wall at about 285 images under one finding)
**Folder:** [./tracks/issue-body-size_20261225/](./tracks/issue-body-size_20261225/)

---

### [x] cut-reasons_20261225: A second reason at the cut, a row carried to the successor

**Description:** The cut check (`scripts/lint-live-evidence.sh --cut`, task 12.1) fails every ledger row that still waits for its event, twelve on 2026-12-25, and Req 7.11 admitted one reason that passes it, harm to consumers. A second is admitted: the owner's decision, recorded in the log, to carry a row to the successor unexercised (`carried to the successor: <event>`, citing that entry). The twelve rows are split by the owner's word of 2026-12-25: carried, marked as harm, shown live on a drill pull request, or left waiting (Req 7.11 amended; task group 28)
**Priority:** medium (no clock; task 12.1, the successor's cut, waits for the check)
**Completed:** 2026-12-25 (#598 the track and Req 7.11; #601 the check, the rows and the record of drill #599, which was closed without a merge)
**Folder:** [./tracks/cut-reasons_20261225/](./tracks/cut-reasons_20261225/)

---

### [x] arm64-function-read_20261224: The function read on every platform a statement speaks for

**Description:** A statement saying "not affected, the vulnerable code is never run" is attached to every platform manifest of its image (Req 6.29), and the report it rests on (Req 6.13) reads a pull request's linux/amd64 build alone; the restore step refuses a stripped arm64 binary, and no step is handed one. The pull request that adds such a statement reads the published images it names, every platform manifest from its own image, the restore step's table keyed by Go release and processor with one built program per pair; an absence or call-site claim cites one report per platform manifest (the council of 2026-12-23; the owner's choice of 2026-12-24, option B; Req 6.73 and 6.74 added; task group 27)
**Priority:** medium (no clock: no statement on an absence or a call-site basis names a current tag today)
**Folder:** [./tracks/arm64-function-read_20261224/](./tracks/arm64-function-read_20261224/)

---

### [~] close-comment-size_20261223: A close comment that stays short, its evidence in the data branch

**Description:** A close comment carries every digest and artifact it rests on and outgrows GitHub's documented limit at about 95 to 160 images sharing one finding; the evidence goes to a file per issue in the data branch, the comment stays short with a link and a checksum, and the closes are applied after that commit (the owner's answer 3 of 2026-12-18; Req 6.47, 6.52, 6.53, 6.57 to be amended; task 26.4)
**Priority:** low (no clock)
**Folder:** [./tracks/close-comment-size_20261223/](./tracks/close-comment-size_20261223/)

---

### [x] status-data-writer_20261223: The status branch takes commits from the rescan's one job alone

**Description:** Any workflow job with write permission on the contents could add a commit of wrong data to the status branch; the rescan's job pushes with a deploy key, and a ruleset refuses every other writer (the owner's request of 2026-12-23; Req 6.71 added; task 26.5)
**Priority:** medium
**Folder:** [./tracks/status-data-writer_20261223/](./tracks/status-data-writer_20261223/)

---

### [x] status-record-size_20261218: The status split by definition, out of the issue, for a catalogue of a thousand images

**Description:** The status issue is the rescan's publication and memory; its body grows by about 12,400 characters a definition (86,839 for seven, past the 65,536 GitHub documents), so no one issue holds 100 definitions. The status as one file per definition and an index, in one declared place with its history (drafted: a data branch), the issue a bounded summary, the page split per definition (Req 6.47, 6.61, 6.66, 6.67 amended; task 26.1)
**Priority:** medium (no clock)
**Folder:** [./tracks/status-record-size_20261218/](./tracks/status-record-size_20261218/)

---

### [x] attest-on-change_20261218: A scan report is attested when its findings change, not on every run

**Description:** Every rescan attests every platform manifest's scan report (Req 6.42), 13.6 of the 38.5 minutes of run 50087212880, each through the public transparency log that failed six digests on 2026-12-11 (the owner's request of 2026-12-18 after the scalability council; Req 6.42 amended; task 26.2)
**Priority:** medium (no clock)
**Folder:** [./tracks/attest-on-change_20261218/](./tracks/attest-on-change_20261218/)

---

### [x] per-digest-lifecycle_20261218: A failed re-attestation holds back only the findings its evidence bears on

**Description:** The lifecycle step applies nothing on a day the re-attestation of any digest failed; measured over 125 rescans, it held the close of #460 twice on 2026-12-11, the first time on a failure that touched none of its evidence. Each platform manifest's evidence becomes its latest attested report, counted for a finding where the day's scan agrees; OpenVEX failures and digests not supported hold nothing (the owner's answers of 2026-12-18 after the second council; no criterion reworded; task 26.3)
**Priority:** medium (no clock)
**Folder:** [./tracks/per-digest-lifecycle_20261218/](./tracks/per-digest-lifecycle_20261218/)

---

### [x] recipe-declared-types_20261217: The consumer recipe verifies every declared attestation type, and no other

**Description:** The recipe rendered into README.md and the manual writes the SPDX SBOM and the OpenVEX steps whatever `verification.required.attestations` declares, and no step for `cyclonedx` or `vuln`, while the policy follows the declaration since task 22.6 (measured 2026-12-16). One step per declared type from its roles, none for an undeclared one, today's blocks unchanged (Req 2.25, 7.8, 9.13; task 25.1)
**Priority:** low (no clock; this repository's declaration renders a right recipe)
**Folder:** [./tracks/recipe-declared-types_20261217/](./tracks/recipe-declared-types_20261217/)

---

### [x] provenance-value-escapes_20261217: The five provenance values reach the policy and the recipe as declared, whatever characters they hold

**Description:** The renderer writes the five provenance expectations as JSON string literals with `ensure_ascii=False`, so U+0085, U+2028 and U+2029 pass unescaped into the policy's YAML block scalar and the recipe's jq program, and PyYAML reads them as line breaks. Measured first through PyYAML, Kyverno, CEL and jq, then refused by name (drafted) or escaped, today's renderings unchanged (Req 2.28, 7.8; task 25.2)
**Priority:** low (no clock; today's values are URLs, a path and a ref)
**Folder:** [./tracks/provenance-value-escapes_20261217/](./tracks/provenance-value-escapes_20261217/)

---

### [x] held-rows_20261211: The status says which findings it held from an earlier day

**Description:** On a day a supported digest is not re-attested or not scanned completely, the status keeps its repository's findings at their last published clocks, and only the digest line says so. On 2026-12-11 the transparency log failed uploads and grafana's card showed under the 13.1.11 digest fifteen rows computed on 13.1.7 the day before. Each held row is marked held since the day its clocks were last computed, with the reason, in the status data, the status issue and the page; which rows are held, and their clocks, stay as they are (Req 6.63, 6.64 amended; task group 24)
**Priority:** medium (no clock)
**Folder:** [./tracks/held-rows_20261211/](./tracks/held-rows_20261211/)

---

### [x] kyverno-policy-kinds_20261209: The published policies in the policy kinds Kyverno 1.20 runs

**Description:** The four policies under `policies/` are `kyverno.io/v1` `ClusterPolicy`, and Kyverno 1.20.0 (2026-11-12) runs none of that kind, from its command line or in a cluster; Renovate's bump #411 waits on it. Each policy moves to `policies.kyverno.io/v1` (`ValidatingPolicy` for the gate policies, `ImageValidatingPolicy` for the admission policy), three keeping their file and name and every fixture its verdict: measured first in both kinds under the pinned 1.19.2, which runs both (ADR 0006), then one policy per pull request, test first, with the renderer, the drift check and the daily admission proof following; the pin moves to 1.20 last. No criterion is reworded; 7.14 is added. Two decisions of the owner come back with it: the restricted standard of finding F16, whose built-in check the new kinds lack (answered 2026-12-09: Kyverno's own published policies carried unedited at a pinned commit, each file held to its checksum, Req 7.14), and the wording of register row M5 (the owner's decision of 2026-12-09 to migrate now; task group 22).
**Priority:** high (the published policies do not run on Kyverno 1.20 and newer; no date forces a step)
**Folder:** [./tracks/kyverno-policy-kinds_20261209/](./tracks/kyverno-policy-kinds_20261209/)

---

### [~] reactivate-grafana_20261110: Grafana returns to the active set, the fix rung reopened

**Description:** Grafana returns to `active_set` by the same switch that removed it on 2026-10-19: the line back, the tracking block re-rendered, the live-state case moved to seven by four test-first, the README and manual rows and the LOG entry in the same pull request; the fix rung reopens for the three undecided HIGH findings on the frozen digest and for the nine transfers of 2026-10-13, whose exit the released 13.1.x line now carries; the first active day and the bot's bump read in a second pull request.
**Priority:** high (three undecided HIGH findings on the frozen digest are waiting on this decision; the oldest has been undecided for 20 days)
**Folder:** [./tracks/reactivate-grafana_20261110/](./tracks/reactivate-grafana_20261110/)

---

## Completed tracks

### [x] requirements-check_20261122: The requirements checked against the code

**Description:** Every live criterion of requirements.md read against the code at one commit, the mechanism named and a verdict given (held, partial, not held, owner-side), the reader documents' statements of behaviour beside it, every finding re-checked by a second reader; each finding put to the owner as a decision; the fixes one pull request per cluster, code test-first; the evidence in the LOG and the ledger (the owner's call of 2026-11-21; task group 20).
**Priority:** high (executes before the successor, task 12)
**Folder:** [./tracks/requirements-check_20261122/](./tracks/requirements-check_20261122/)

---

### [x] go-function-presence_20261210: Which vulnerable functions each Go binary contains, read from the binary itself

**Description:** govulncheck in binary mode reads which functions are compiled into a binary, as a copy of their own or as an inlined copy, but only when the binary keeps its symbol table; on a stripped binary it prints every function an advisory names as found. Four of the five images with Go binaries are stripped, and Req 6.13 to 6.16 were written around govulncheck's level names. Every Go binary is now read precisely, stripped or not: a step of this repository's own finds, in the runtime's module record, the one address govulncheck needs and gives that symbol back to the exported copy, and govulncheck, unedited, reads (measured on three stripped binaries on 2026-12-10); advisories Go's database lacks are written as OSV records under `triage/go-advisories/`; the report says per finding whether a listed function is present, the package present without it, no listed package present, or not measured; a present function forbids "not affected, code never run" unless the log shows every call into it unrun. Measured first (ADR 0007), then the step, the folder and the report test-first, the texts last (6.13 to 6.16 reworded, 6.69 added; low finding F67; the owner's decision of 2026-12-10, route A with the caller clause; task group 23).
**Priority:** medium (no clock; no statement rests on govulncheck today)
**Folder:** [./tracks/go-function-presence_20261210/](./tracks/go-function-presence_20261210/)

---

### [x] smoke-proof_20261215: Every image started once before it is published

**Description:** No step of this repository starts an image before it is published: the e2e starts an image only through a chart and only the published digest the chart pins. On 2026-12-14 valkey 9.2.2 was published that way, and the plain valkey image has never been started by a test at all; in the thirty nights to 2026-12-14 the nightly published ten new package sets with no pull request. Every image of an active definition is now started once, on a pull request and on every platform of a release, before its scan, signature and tags, with no network, a read-only root filesystem and no capabilities, and must print its declared text with its version within 60 seconds; the check is declared per definition in the policy file and held there in validation (the owner's option B of 2026-12-15; Req 5.11 to 5.14 added, 7.7 amended; task 17.5)
**Priority:** medium (no clock; no broken image on record)
**Folder:** [./tracks/smoke-proof_20261215/](./tracks/smoke-proof_20261215/)

---

### [x] product-record_20261211: A record per product, its kind and its proof of origin, and each definition held to it

**Description:** The software of the seven images arrives one of two ways, built from source on GitHub or Grafana's finished program from Grafana's own site, and each way, the kind, brings its own Renovate rule, its own daily origin check and its own merge rule; the kind is written nowhere and `lint-pins.sh` guesses it from the source address. Before ADR 0002 that let grafana's pin sit at 13.0.4 while 13.1.1 shipped, unseen. One record per active definition in `catalogue-policy.yaml` declares its kind and its proof of origin, and one lint holds every active definition to it in validation: a record missing or stray, a kind or a proof the code does not know, a source address the kind's rule and check do not reach, and a stated proof other than the record's each fail by name. The owner's choice A of 2026-12-11: the update track stays in renovate.json5 and the proof's comment in the definition; and the same day's answers: the manual's archetype names, and a deactivation comments the record out to compare later. The fifth of the small steps of RFC 0003 in this repository (Req 7.7 amended, 7.16 added; task 21.6).
**Priority:** medium (no clock)
**Completed:** 2026-12-11 (phase 0 as #515, phase 1 as #516; the live refusal in the LOG entry of 2026-12-11, in validate run 48701124446, valkey's record given the other kind; built beyond the plan, each in its deviations log: an address in quotes no Renovate rule reads, a definition that names no source, everything read before the first verdict)
**Folder:** [./tracks/product-record_20261211/](./tracks/product-record_20261211/)

---

### [x] policy-runs-on_20261210: Each job's runner declared in the policy file and held to it

**Description:** Fourteen jobs in seven workflow files name their runner in a `runs-on:` line that GitHub reads as written, thirteen `ubuntu-latest` and e2e's job pinned to `ubuntu-24.04` for kind issue 3795, and the policy file names none. The runner is declared in `catalogue-policy.yaml`, as one default for every job and an exception for e2e's job with its reason, and `scripts/lint-workflow-policy.sh` holds every job's line to it both ways, the mechanism of the schedule; a job's entry may then carry a runner without permissions. No workflow file changes. 7.7 and 7.10 are amended, no criterion is added. The fourth of the small steps of RFC 0003 that the owner placed in this repository on 2026-12-07; the owner chose on 2026-12-10 how the runner is written down: one default and its exceptions (B).
**Priority:** medium (no clock)
**Completed:** 2026-12-10 (phase 0 as #510, phase 1 as #513; the live refusal in the LOG entry of 2026-12-10, in validate run 48643706167, thirteen jobs differing and ten shown, GitHub's cap of error annotations per step; built beyond the plan, each in its deviations log: a group's labels as one label, an empty permissions block, an empty entry, a runner declared for a reusable-workflow job)
**Folder:** [./tracks/policy-runs-on_20261210/](./tracks/policy-runs-on_20261210/)

---

### [x] policy-registry_20261209: Each definition held to the declared registry namespace

**Description:** The registry namespace is declared once, `verification.registry`, and each definition repeats it in its `image:` line. Every definition's line is held to the namespace in validation by one script with a suite, which the build calls for its own definition where it has four lines of its own today: a build job starts for a definition whose own file changed, so that check never meets a definition a pull request forgot to move. The schema gains the namespace's form. The registry's host stays text at the two logins and at the e2e cluster's pull credentials, by the owner's decision of 2026-12-09, with one row in the register of steps done by hand. The third of the small steps of RFC 0003 that the owner placed in this repository on 2026-12-07 (Req 7.15 added; task 21.4).
**Priority:** medium (no clock)
**Completed:** 2026-12-10 (phase 0 as #505, phase 1 as #507; the live refusal in the LOG entry of 2026-12-10, in validate run 48438541363 and in the job "build valkey" of build run 48438541614. Carried: the first build on main that builds a definition, which is the first run of the build's call of the script there, is read when it is there)
**Folder:** [./tracks/policy-registry_20261209/](./tracks/policy-registry_20261209/)

---

### [x] policy-addresses_20261208: The log address and the feed addresses taken from the policy file

**Description:** The transparency log's address is declared as `verification.rekor` and read by the verification renderer and by the re-attestation's retention lookup; the EPSS address is read from `feeds.first-epss`; none keeps a default, a file without the address is a refusal naming the key. A workflow's top-level `env:` block is declared and held equal by the workflow policy lint, with the Trivy and Grype database variables in it as aliases of their feeds. Today the policy file lists the feeds as copies that nothing reads, and the log's address stands twice in code. cosign's own calls stay as they are. The second of the small steps of RFC 0003 that the owner placed in this repository on 2026-12-07 (Req 7.13 added, 7.7 and 7.10 amended; task 21.3).
**Priority:** medium (no clock)
**Completed:** 2026-12-09 (phase 0 as #498, phase 1 as #500; the two live refusals in the LOG entry of 2026-12-08. Carried: the first rescan on main after the merge, which is the first live run of the EPSS lookup's and the re-attestation's reads, is read when it is there)
**Folder:** [./tracks/policy-addresses_20261208/](./tracks/policy-addresses_20261208/)

---

### [x] policy-schema_20261207: The policy file held to a schema

**Description:** `catalogue-policy.yaml` gets a yamale schema beside it and one thin script that runs it in validate: a key the schema does not name, a missing required key or a value it does not admit fails naming the key by its dotted path and Req 7.12. Each reader refuses only what it reads, so a misspelled key that no reader asks for passes in silence today. The readers stay as they are. The first of the small steps of RFC 0003 (pull request #473) that the owner placed in this repository on 2026-12-07.
**Priority:** medium (no clock; the later small steps add keys to the same file)
**Completed:** 2026-12-08 (phase 0 as #492, phase 1 as #494; the live refusal in the LOG entry of 2026-12-08. Carried, the owner's calls from #494's description: the six findings in existing scripts, none fixed by the track, and the rules that are the schema's own)
**Folder:** [./tracks/policy-schema_20261207/](./tracks/policy-schema_20261207/)

---

### [x] docs-consolidation_20261120: The documentation consolidated, every lane drawn with the decisions behind it

**Description:** Every lane of the pipeline drawn as one Mermaid graph whose steps name the criterion and decision they rest on, the SLSA provenance lane first; the working notes moved to `docs/archive/`; overlapping documents merged into fewer, each topic explained once and the contradictions fixed; relative links checked in the pull request gate (Req 9.20, 9.21; design Decision 16; task group 19).
**Priority:** high (the successor is seeded from this tree, task 12.1)
**Completed:** 2026-11-22 (phases 0 to 5 as #428, #429, #430, #433, #434 and #435; the evidence in the LOG entry of 2026-11-22. What drawing the lanes found in the code is input to the requirements-vs-code track; carried, nothing to build: the `valkey-compat` comment, with that definition's next change)
**Folder:** [./tracks/docs-consolidation_20261120/](./tracks/docs-consolidation_20261120/)

---

### [x] slsa-build-l2_20261028: SLSA Build L2, provenance from the platform's signed claims, verifiable, demanded from the successor's epoch

**Description:** Measured against SLSA v1.2, the catalogue meets Build L1 and the hosted half of L2; its BuildKit provenance is unsigned and written by the job. One provenance attestation per index and platform manifest at release, generated by GitHub's provenance service from the signed OIDC token's claims and signed under the build workflow's identity; the expectations declared in the policy file, the rule rendered, a consumer step, a smoke-test assertion that fails on a null, a daily coverage report, the claim stated never above what the policy demands; required from the successor's first release (Req 2.9, 2.10, 2.23, 2.25, 2.27 to 2.29, 7.7, 9.19; design Decision 15; task group 18).
**Priority:** high (a stated goal; executes before the successor, task 12)
**Completed:** 2026-11-20 (phases 2 to 6 as #414, #421, #422, #423, #425 and #426; the evidence in the LOG entry of 2026-11-20. Carried, nothing to build: the first scheduled release and the first scheduled rescan in the mode `report` with the statement, and the spike's scratch package, the owner's)
**Folder:** [./tracks/slsa-build-l2_20261028/](./tracks/slsa-build-l2_20261028/)

---

### [x] retirement_20261107: The drill definition retired, the drill program closed, the ledger complete

**Description:** The drill definition retired at level 2 of the retirement table: its active-set line, proofs entry, directory and empty lane removed in one pull request with the live-state case moved to six, test-first; the record completed (the LOG entry, the eight drill entries given their findings paragraph, the README and manual rows, the ledger complete); the upstream repository archived by the owner; the first dispatched rescan after read for the issues closing on evidence and the definition leaving the status; task group 16 closed.
**Priority:** high (the live program's last task; a scheduled rebuild republishes the withdrawn definition every day until this merges)
**Completed:** 2026-11-08 (#377 merged as ea59ee1, the track; #378 the retirement, merged as b90900f; the upstream archived 08:07Z; the dispatched rescan after read; the evidence in #379; task group 16 complete)
**Folder:** [./tracks/retirement_20261107/](./tracks/retirement_20261107/)

### [x] revocation_20261105: A revocation, its advisory and the runbook, the drill digest withdrawn, live

**Description:** The drill definition's current digest recorded as revoked with reason drill while its three tags still reference it (a withdrawal, Move B1, the one entry the schema admits before the move), the advisory drafted first, the dispatched rescan red at the posture step naming the three tags, the package version deleted by the owner, the next dispatched rescan green with the entry listed, the advisory published or kept at the owner's call; ledger rows 9.4, 9.5 and 9.7 exercised.
**Priority:** high (the live program; the last three drill rows)
**Completed:** 2026-11-07 (#371 merged as 62918cf, the track; the advisory GHSA-mxcv-w9jx-vj6j drafted; #374 the entry, merged while the three tags still referenced the digest; the dispatched rescan 42130207670 and the scheduled rescan 42233459314 red at the posture step by name; the version deleted by the owner on 2026-11-07; the dispatched rescan 42362729195 green with the entry listed; the evidence in #376: rows 9.4, 9.5 and 9.7 exercised)
**Folder:** [./tracks/revocation_20261105/](./tracks/revocation_20261105/)

### [x] private-report_20261031: A report through the private channel, handled as the policy promises, live

**Description:** One private vulnerability report filed by the owner, titled as a drill, received through the channel SECURITY.md names, acknowledged, examined against the catalogue's records, answered and closed as a drill, the elapsed times recorded against no promised window; ledger row 9.2 exercised.
**Priority:** high (the live program; runs beside the switches drill, no scheduled run involved)
**Completed:** 2026-11-05 (#358 merged as dcda06f, the track; the owner's own attempt refused with 403 on 2026-11-02; the report GHSA-6xgw-5wvx-p8xx filed from a non-collaborator account at 13:29Z, acknowledged 13:55Z, answered and closed as a drill 13:59Z, nothing published; the evidence in #370: row 9.2 exercised)
**Folder:** [./tracks/private-report_20261031/](./tracks/private-report_20261031/)

### [x] auth-mismatch_20261105: A true authenticity mismatch, the drill definition's tag moved by its maintainer, live

**Description:** The drill definition's pinned tag moved by its maintainer to an unsigned commit, the daily re-verification reporting the first true mismatch by name and filing the supply-chain issue, the owner deciding what the signal means (M18) and restoring the original tag object, the rescan verifying again, the issue closed with the reason; ledger row 3.10 exercised, 3.13 kept with its reason.
**Priority:** high (the live program; the one row that needs an upstream signal to move)
**Completed:** 2026-11-05 (#367 merged as ec04bfd, the track; the owner's tag move at 10:29Z and restore at 10:54Z; the dispatched rescans 42011386908, red at the authenticity step and filing #368, and 42014582733, green; #368 closed by the owner with the decision; the evidence in #369: row 3.10 exercised, 3.13 kept)
**Folder:** [./tracks/auth-mismatch_20261105/](./tracks/auth-mismatch_20261105/)

### [x] switches_20261030: The switches, one run each: the page off, every rebuild published, live

**Description:** Two declared switches flipped for one day through one pull request and flipped back through another: `release.publish_policy` always, so the scheduled rebuild publishes every active definition whatever the comparator says (seven releases, the chart digest pull request following), and `release.page` false, so the scheduled rescan skips the page and the served page keeps the previous day's data; Req 6.62's failure branch by the owner disabling Pages for one run, their call.
**Priority:** high (the live program; two rows no other drill reaches)
**Completed:** 2026-11-03 (#356 merged as c0177f6, the track; #357 the flip, 438d456; the scheduled rebuild 41302227631 of 2026-11-01 publishing all seven active definitions and the scheduled rescan 41311884446 skipping the page; #359 the revert, 2338535; Renovate's digest pull requests #360, #361 and #362 automerged on 2026-11-03 once the e2e gate was repaired; the evidence in #365: rows 2.17 and 6.62 exercised, the latter by the owner's Pages action around two dispatched rescans of 2026-11-04; 2.15, 3.12 and 6.61 appended)
**Folder:** [./tracks/switches_20261030/](./tracks/switches_20261030/)

### [x] active-set-entry_20261030: The drill definition's directory removed, its active-set entry refused by name, live

**Description:** The drill definition's directory removed on a drill branch never merged while its active-set entry stays: validation refuses the entry by name (Req 1.19, the one refusal of task 16.11 nobody had seen live), read in two commits so that the lane's own guard and the active-set line are both recorded; ledger row 1.19 exercised.
**Priority:** high (the live program; no clock, no switch)
**Completed:** 2026-10-30 (#353 merged as af626ea, the track; the drill pull request #354, never merged, two commits refused by name, the first by the accepted-risk lint on the missing definition, the second at the active-set step with the Req 1.19 line; the evidence in #355: row 1.19 exercised)
**Folder:** [./tracks/active-set-entry_20261030/](./tracks/active-set-entry_20261030/)

---

### [x] drill-regression_20261029: The drill's HIGH brought back, the closed issue reopened on the lapse, live

**Description:** The drill definition's HIGH brought back by removing its bump, accepted for one day rather than merged over the red gate, released with an `affected` statement; from midnight UTC Trivy drops the entry, the scheduled rescan lists the finding as reported again and reopens its closed issue #325 by name, the status carrying first seen 2026-10-18; the lapsed entry removed the same day, the finding undecided until the definition retires.
**Priority:** high (the live program; the last drill on the drill definition's findings)
**Completed:** 2026-10-30 (#347 merged as c0c8850, the track; #348 as ec90a95, the regression under a one-day acceptance, released 2026-10-29 23:55Z with an `affected` statement; the scheduled run 41060449312 of 2026-10-30 reopening #325 by name once Trivy dropped the lapsed entry, first seen 2026-10-18 carried; the evidence in #351 with the entry removed, the finding undecided until 16.16)
**Folder:** [./tracks/drill-regression_20261029/](./tracks/drill-regression_20261029/)

---

### [x] drill-fix_20261028: The drill's findings fixed, the issue closed on the attested SBOMs, the fix clock, live

**Description:** The drill definition's two findings fixed by a `go/bump@v2` step in its fetch phase (the catalogue's fix lane, M10): the pull request green at the gate by the fix, the release on main, the next scheduled rescan closing issue #325 as `resolved:fixed` on the attested SBOMs and publishing both findings as fixed with their fix times, the CRITICAL's exception retired as moot. The way out the fail-closed gate named, and the fixed finding drill 16.7 brings back.
**Priority:** high (the live program; 16.7 needs a fixed finding)
**Completed:** 2026-10-28 (#341 merged as a403884, the track; #342 as 57ebed4, the bump, green at the gate by the fix; main's release 40769247657 to `sha256:5cacd03bc770...` with no statement and the fixed versions in the SBOMs; the owner's dispatch 40788144199 closing #325 `resolved:fixed` and publishing both findings fixed 10 days after first seen; the evidence in #344 with the CRITICAL's exception retired as moot)
**Folder:** [./tracks/drill-fix_20261028/](./tracks/drill-fix_20261028/)

---

### [x] fail-closed-release_20261027: The fail-closed release gate refuses a release, the digest frozen, live

**Description:** The fail-closed release switch turned on for one dispatched build of the drill definition, whose HIGH is uncovered since task 16.4: the release-time scan names the finding per platform manifest, the gate signs, attests and tags nothing, the pushed digest stays frozen and pullable by digest, the next scheduled rescan neither enumerates nor re-attests it; the switch back off the same day unless the owner keeps it; the way out is drill 16.6's fix.
**Priority:** high (the live program; possible today, before 16.6 fixes the finding)
**Completed:** 2026-10-28 (#333 merged as 06c9b6e, the track and the task text's amendment; #334 as 8ea59f4, the switch on; the owner's dispatch 40691384018 refused at the fail-closed release gate by name, the digest `sha256:925dd22c2ead...` frozen, pullable by digest, unsigned, unattested, untagged; #335 the switch off the same day; the evidence in #336: rows 2.11 and 2.13 exercised; a first dispatch before the switch released the definition instead, recorded)
**Folder:** [./tracks/fail-closed-release_20261027/](./tracks/fail-closed-release_20261027/)

---

### [x] over-ceiling_20261027: An undecided finding past its ceiling, the alarm raised and cleared, live

**Description:** The drill definition's undecided HIGH, ten days old, put over its ceiling for one rescan: `triage.kev_ceiling` lowered to one day in one pull request, the owner's dispatch with `drill: kev-synthetic` listing the finding, the status issue and the page publishing over ceiling: 1 with the row marked (the first live over-ceiling flag), the value restored the same day, the next scheduled run clearing the alarm on the declared feed. The HIGH ceiling the task text named cannot go under 60 days: `triage.ceilings` also tiers every standing exception and bounds the lint, and grafana's nine transfers run 60 days.
**Priority:** high (the next drill of the live program; 16.6 fixes the finding after it)
**Completed:** 2026-10-28 (#330 merged 2026-10-27 as 0d3eae5, the track and the task text's amendment; #331 as 16727ab, `kev_ceiling` to one day; the owner's dispatch 40578319282 with `drill: kev-synthetic`: the finding listed, `9 / 1`, `over ceiling: 1` on the status issue and the page, the row and the card marked, the run green; #332 as ebd0f65, the value restored the same day; the scheduled run 40693681245 of 2026-10-28 clearing it on CISA's feed; the evidence in #339: rows 6.46, 6.47 and 6.49 re-observed, the follow-up item on the three readers of `triage.ceilings`)
**Folder:** [./tracks/over-ceiling_20261027/](./tracks/over-ceiling_20261027/)

---

### [x] exception-lapse_20261025: The drill's exception expires, the lapse seen on every plane, live

**Description:** The drill definition's HIGH exception, re-decided to one day by task 16.3, expires on 2026-10-26: Trivy counts the finding again from midnight UTC, the rescan recompiles and re-attests the document with the finding `under_investigation` and its first-seen time carried, the status shows it undecided, a cve issue is filed, the gate on a drill pull request refuses the finding as uncovered, and on the second day the lint reports the entry as past and the compiler names the lapse; the entry is then removed for task 16.5; ledger rows 6.9, 6.10 and 6.41 filled (Req 6.9, 6.10, 6.41, 7.11; task 16.4).
**Priority:** high (the next drill of the live program; 16.5 needs the finding undecided)
**Completed:** 2026-10-27 (#321 merged 2026-10-25 as a9c55bb, the track and the task text's amendment; the scheduled run 40328859055 of 2026-10-26: Trivy counting the finding again, the document re-attested under_investigation, the status undecided, issue #325 filed, the expiries step at 0 days, the page lapsing; the drill pull request #324, red at the scan gate by name, never merged, validate red on it from day two; the scheduled run 40503212074 of 2026-10-27: the lint's `is in the past`, the page lapsed, the compiler's lapse note in the attested document; the evidence in #329: rows 6.9, 6.10 and 6.41 exercised, the lapsed entry removed, the finding undecided for 16.5)
**Folder:** [./tracks/exception-lapse_20261025/](./tracks/exception-lapse_20261025/)

---

### [x] deliberate-violations_20261025: Deliberate violations, one pull request, every lint refuses by name, live

**Description:** One drill pull request, never merged, twenty-one commits each carrying one deliberate violation of a codified convention and undoing the previous one, so that every lint and gate that has never refused anything live refuses by name: the pin lint, the active set, the compat clock, the proof lint, the accepted-risk lane, the VEX product lint, the LOG anchors, the rendering drift check, the workflow policy, the revocation schema, the kyverno gate; fifteen ledger rows filled, four re-observed (Req 7.4, 7.11; task 16.15).
**Priority:** high (the owner's call of 2026-10-25; no clock involved)
**Completed:** 2026-10-26 (#322 merged 2026-10-25 as c1c8aa6, the track; the drill pull request #323, thirty commits, every one red by name, never merged; the evidence in #326: rows 1.6, 1.11, 1.12, 1.18, 4.8, 5.8, 5.10, 6.11, 6.12, 6.19, 6.25, 6.39, 7.10, 9.6 and 9.18 exercised, 4.2, 4.3, 4.6 and 7.9 re-observed)
**Folder:** [./tracks/deliberate-violations_20261025/](./tracks/deliberate-violations_20261025/)

---

### [x] kev-ceiling_20261024: The KEV ceiling on a standing exception, both arms refuse by name, live

**Description:** The drill definition's HIGH enters the KEV set through the `kev-synthetic` drill input and its standing 90-day exception is refused by both arms by name: the rescan on a dispatch (Req 6.51, the run red and publishing with KEV yes), the gate on the drill pull request's first commit (Req 6.50); the same pull request re-decides the exception to one day from its decision date, within the KEV tier and the window drill 16.4 watches lapse, and merges; a second dispatch shows the pass; ledger rows 6.50 and 6.51 filled (Req 6.46, 6.50, 6.51, 7.11; task 16.3)
**Priority:** high (the next drill of the live program; 16.4 and 16.5 build on its exception)
**Completed:** 2026-10-25 (#318 merged as a764a23, the track and the amendment, revised to one day before the merge; #319 merged as 714614f, the drill: the owner's dispatch 40187973579 red by name on the standing exception and publishing with KEV yes, build run 40188092683 red by name at the gate, the re-decision to one day; the pass on the owner's dispatch 40191153604 and the closure in #320; rows 6.50 and 6.51 exercised)
**Folder:** [./tracks/kev-ceiling_20261024/](./tracks/kev-ceiling_20261024/)

---

### [x] kev-drill-input_20261023: The KEV drill input, a feed outage fails closed in both arms, live

**Description:** A `drill` input on `rescan.yml`'s dispatch substitutes a declared value for the KEV feed for one run (`kev-outage`: an address under `.invalid` that never resolves; `kev-synthetic`: a feed of this repository naming the drill definition's HIGH, for task 16.3), the policy lint holds the input's allowed values beside the crons and the permissions, and both fail-closed branches run live for the first time: the gate on a drill branch never merged, the rescan on a dispatched run that is red by name and publishes attestations only; the ledger rows 6.59 and 6.60 filled (Req 6.59, 6.60, 7.7, 7.10, 7.11; task 16.8).
**Priority:** high (the next drill of the live program; 16.3 depends on it)
**Completed:** 2026-10-24 (#308 merged 2026-10-23 as a5decb6, the spec amendment and the track; #310 merged 2026-10-23 as 9e62294, the input, the declarations, the lint, the reader; the drill observed in #314: the gate's half red on #313, never merged, build runs 40021724071 and 40021765400; the dispatched run 40024066594 red by name, the status and the page withheld; the scheduled run 40088952931 green with the status and the page published; rows 6.59 and 6.60 exercised)
**Folder:** [./tracks/kev-drill-input_20261023/](./tracks/kev-drill-input_20261023/)

---

### [x] retire-grafana_20261019: Grafana deactivated, the documented switch exercised live

**Description:** Grafana's line leaves the active set and nothing else changes under its directory or chart: no new build, tag, bump or e2e install, everything published kept with its attestations and daily planes; the switch, never exercised live, flips the ledger's 1.15 and 1.16 rows by nature; the twelve moot exceptions of 2026-09-03 retired with their evidence in the same pull request (Req 1.13 to 1.16, 3.2, 6.7, 6.11, 7.11). The four levels of retiring an image are kept in the spec.
**Priority:** high (the owner's call of 2026-10-19)
**Completed:** 2026-10-20 (#290 merged 2026-10-19 as 04c6eeb, the switch and the twelve exceptions retired; the first inactive day observed in #292 and #295: no grafana job in four builds, the rescan's first non-empty inactive check, run 39417467219; rows 1.15 and 1.16 exercised)
**Folder:** [./tracks/retire-grafana_20261019/](./tracks/retire-grafana_20261019/)

---

### [x] drill-definition_20261017: The drill definition and its first findings (task 16.2)

**Description:** drill-app, the owner's purposely vulnerable copy of hardened-app, joins the catalogue as pull request 1 of the onboarding flow with the catalogue's first declared none proof; the scan gate names its two findings, the owner decides them one at a time, main publishes the first digest, and the evidence lands in the ledger and the LOG (spec task 16.2; Req 1.13, 1.14, 5.9, 6.1, 6.3, 6.13, 7.11, 9.11). The first track of the live-drill program; one track per drill from here.
**Priority:** high (the first live drill; unblocked by the proof-kinds track on 2026-10-17)
**Completed:** 2026-10-19 (#286 merged 2026-10-18 as 1b941ea with the definition and the two decisions; the evidence pull request closes the track)
**Folder:** [./tracks/drill-definition_20261017/](./tracks/drill-definition_20261017/)

---

### [x] proof-kinds_20261015: Proof kinds per definition

**Description:** The functional proof declared per definition in the policy file; the chart probe stays the default; a `none` with a reason is admitted, reported by name on every run and refused when malformed or when a chart deploys the definition (spec task group 17: 17.2 reader, 17.3 lint, 17.4 docs; the review-by date dropped 2026-10-16).
**Priority:** high (unblocks drill 16.2)
**Completed:** 2026-10-17 (#273 reader, #281 lint, #282 docs merged by squash; spec #271, context #272)
**Folder:** [./tracks/proof-kinds_20261015/](./tracks/proof-kinds_20261015/)

---

## Archived tracks

| Track ID | Type | Reason | Archived | Folder |
| --- | --- | --- | --- | --- |
