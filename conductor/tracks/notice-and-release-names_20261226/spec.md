# Track specification: The notice names each advisory, the cve issue names the release

## Overview

**Track ID:** notice-and-release-names_20261226
**Type:** feature
**Priority:** medium (no clock: supply-chain-agent's phase 3 waits for addition 1; nothing waits for addition 2)
**Created:** 2026-12-26
**Author:** the owner, drafted by the agent
**Spec source:** the owner's request of 2026-12-26, two criteria worded in supply-chain-agent's track cite-reports_20261225 (`for-dhc-pipeline.md`); the answers of the sessions working on supply-chain-agent and on task 26.7, the same day; `.specs/dhc-catalogue-mvp/tasks.md` task group 30

### Description

supply-chain-agent (`sca`) is a program outside this repository. It reads a cve issue, proposes a VEX statement, and cites this repository's own reports. Two texts it reads say less than the pipeline knows.

**Addition 1: the notice (new, Req 6.77).** A pull request that adds an execute-path statement has its published images read (Req 6.73), and each Go binary gets one notice. That notice counts the answers and names an advisory only where its entry is hand-written. From build run 51615086375, 294 characters:

```text
ghcr.io/mm-weber/dhc/grafana@sha256:86773a17...: usr/share/grafana/bin/grafana: 6 listed functions present, 0 package present without a listed function, 3 no listed package present, 0 not measured; x_DHC-2026-137181: listed functions present
```

Which six are present cannot be read from it. So a program cannot compare the report with a statement about one CVE. The rows are in the job's summary, which GitHub's API does not hand out; notices it does.

**Addition 2: the issue's row (Req 6.75 reworded).** Since #602 a new cve issue names `ghcr.io/mm-weber/dhc/grafana`. It does not say which release it was filed for. With this change it reads `ghcr.io/mm-weber/dhc/grafana:13.1.11-alpine3.23`.

**What addition 2 is worth.** Less than addition 1, by its proposer's own word. The release examined does not change: `sca publish` refuses a release this repository no longer lists, so the current one is examined either way. The tag only lets a proposal say "filed for 13.1.7, examined 13.1.11". Open question 1 asks whether to build it.

### Today, on main f10f5d3f

| Part | Today | Where |
| --- | --- | --- |
| The notice of a published manifest | an awk program over the report; the counts, then each `x_` row | `scripts/go-function-published.sh`, below "One notice per Go binary" |
| The notice of a pull request's own build | the same awk program, a second copy | `.github/workflows/build.yml`, the function report's step |
| The report's row | answer, advisory id, aliases, source, modules, functions, sorted by id | `scripts/go-function-report.sh` |
| The issue's row | each repository once, sorted; the title is made from the same list (#604) | `triage/rescan/report.go`, `renderIssue`, `imageRows` |
| Which tags a digest carries | `enumeration.tsv`: repository, tag, digest, platform, manifest, status. The reporter is not given it | `rescan.yml`, step "build issue set (tested reporter)" |
| The row read back | a tag or digest is dropped at once: a bare name, a tag, an unknown tag and a digest each select the same manifests (run by the session of task 26.7 on the code of #602) | `triage/rescan/lifecycle.go`, `imageRepo` |

### Measured

| Question | Result | How |
| --- | --- | --- |
| How long may a notice be? | 4,096 characters; GitHub's runner cuts the rest without a word | the runner's source at v2.339.1, `ExecutionContext.cs` lines 146 and 813 |
| How many notices does one step keep? | 10; later ones are in the log only | the same file, lines 144 and 849 |
| How long is the longest notice in the new form? | 3,004 characters for grafana's server with 42 advisories; 1,811 for the elasticsearch plugin with 25 | computed over the reports in supply-chain-agent's replays |
| How many entries fit in an issue? | 928 of 62 characters (a repository of 43, a tag of 18), 913 with a repository of 44; without the tag 1,291 names of 44 characters | `imageRows` of #604's code; 1,000 tagged entries give 59,961 bytes and `73 of 1000` |

### The design

1. **One script writes the notice.** `scripts/go-function-notice.sh <reference> <report.md>` replaces both copies of the awk program (open question 2).
2. **The form.** Everything up to and including `<n> not measured` stays as it is. Then, for each row of the report: `; <id> (<alias>, <alias>): <answer>`, without brackets where there is no alias.

   ```text
   ...: usr/share/grafana/bin/grafana: 6 listed functions present, 0 package present without a listed function, 3 no listed package present, 0 not measured; x_DHC-2026-137181: listed functions present; GO-2026-9901 (CVE-2026-999674): listed functions present
   ```

   The GO and CVE ids in the last part are made up.
3. **The answer is one of four fixed texts:** `listed functions present`, `package present, no listed function`, `no listed package present`, `not measured`. The reason of a `not measured` row stays in the report: it is free text, can hold `;`, and grafana's are hundreds of characters long.
4. **Order: newest first, by number.** Hand-written entries first, then Go's ids from the newest down; the report's own order is by text, where `GO-2026-10000` comes before `GO-2026-9901`. What does not fit is left out from the end, so the oldest ids go first. A new statement is nearly always about a new advisory.
5. **At most 4,000 bytes.** If not every advisory fits, the last part reads `; <n> of <m> advisories left out`. The 96 below GitHub's limit are a margin. It is a constant of the script and no policy key: it follows GitHub's limit.
6. **The issue's row gets the tags from the enumeration.** The reporter takes `--enumeration`, maps each platform manifest to the index digest it belongs to and to that digest's tags, and keeps the full release tags: those no other tag of the repository continues (the terms' *floating catalogue tag*, with the same text after the version).
7. **What stays.** The title keeps bare names. `Issue.Images` keeps the platform manifests, which the Grype step scans. The second row keeps its label `Images left out`, because the lifecycle reads it back, and counts entries.

### Considered and not built

- **The reader takes the job summary.** GitHub's API does not give it.
- **An artifact with the report as JSON.** A second format to hold beside the first, and it expires. The notice needs neither.
- **Several notices per binary.** A step keeps ten; grafana has three binaries already.

8. **A notice that cannot be written is a failure.** The script ends by name on a row it cannot read and prints no notice; the read of a published manifest and the evidence gate of a pull request's build are red then.

## Functional requirements (EARS)

### FR-1: The notice names each advisory (Req 6.77)

WHEN THE Scan Pipeline reports on a platform manifest under criterion 6.73 THE Scan Pipeline SHALL name, in its notice on each Go binary beside that notice's counts, every advisory that report holds a row for, each once with its identifier, its aliases and its answer.

**Acceptance criteria:**

- [x] A report with a Go id with one alias, one with none and a hand-written id with two: the exact line of the form above; seen failing first
- [x] A `not measured` row with a reason that holds `;` and a number: the notice reads `<id>: not measured` and holds no part of the reason
- [x] The text up to `not measured` is byte for byte today's
- [x] A binary the scan refused, which has no rows: its notice counts `1 not measured` and names no advisory

### FR-2: What does not fit is counted (Req 6.77)

IF a notice cannot hold every such advisory THEN THE Scan Pipeline SHALL state in that notice how many are left out of how many.

**Acceptance criteria:**

- [x] A report with 100 rows: at most 4,000 bytes, the last part `; <n> of 100 advisories left out`, and named plus left out is 100; seen failing first
- [x] The last length at which every advisory fits has no such part; one row more has it
- [x] The hand-written ids and the newest Go ids are the ones named

### FR-3: The issue names the release (Req 6.75)

WHEN THE Scan Pipeline builds a cve issue's body THE Scan Pipeline SHALL name in its row of affected images each affected repository once for each full release tag that an affected supported digest of it carries, and once without a tag for such a digest that carries none.

**Acceptance criteria:**

- [x] A grafana digest carrying `13-alpine3.23`, `13.1-alpine3.23` and `13.1.11-alpine3.23`, two platform manifests: one entry, `ghcr.io/mm-weber/dhc/grafana:13.1.11-alpine3.23`; seen failing first
- [x] `valkey` and `valkey-compat`, which publish to one repository: two entries, `...:9.2.2-alpine3.23` and `...:9.2.2-alpine3.23-compat`
- [x] A digest that is supported through a floating tag alone while its full tag is no longer listed: named with the full tag it still carries
- [x] A digest with floating tags alone: the bare repository
- [x] The title and `Issue.Images` unchanged
- [x] An enumeration that is missing or cannot be read: the step fails by name and no issue set is built, never a row without tags

### FR-4: The budget and the close count entries (Req 6.75, 6.56)

THE Scan Pipeline SHALL hold a cve issue's whole body to 60,000 bytes and count each entry left out, and SHALL grade a close whose row leaves an entry out as resolved:absent.

**Acceptance criteria:**

- [x] The two limits of today's tests measured again with tagged entries; the documents carry the new figures
- [x] An issue filed with digests, with bare names and with tags is graded the same on the same SBOMs; proved by mutation

### FR-5: Seen live and recorded (Req 7.11)

THE Repository SHALL record each addition's first live reading in its ledger and LOG.

**Acceptance criteria:**

- [x] Addition 1: the notices read back through GitHub's API on a drill pull request that is closed without a merge, each one's ids equal to those of the report in the same job
- [ ] Addition 2: the first cve issue a scheduled rescan files after its merge
- [x] The left-out count of a notice is proved by test alone, and row 6.77 says so

## Scope

### In scope

- `scripts/go-function-notice.sh` and its suite, its two callers, the suite's step in `validate.yml`
- `triage/rescan/report.go`, `cmd/rescan-report`, their tests, and the reporter's two calls in `rescan.yml`
- Req 6.77, 6.75 and one phrase of 6.56; the manual, `triage/README.md`, the ledger, the LOG

### Out of scope

- supply-chain-agent's own code. Its reader today takes entries with a digest alone and refuses a bare name or a tag for the whole issue, so an issue in the form of #602 is unreadable for it until its phase 2, with or without addition 2
- Issues already filed: their rows stay
- An image with more than ten Go binaries: its later notices are dropped by GitHub today as well. The catalogue's most is three. Noticed, not changed here
- Task 26.7 (its own criterion, 6.78) and task 26.8

## Dependencies

- Task 26.7 also rewords 6.56, in another phrase of the same line. Whichever pull request merges second rebases
- Addition 2 changes the row ledger row 6.75 waits to see. An issue filed before it merges shows the bare names of #602

## Open questions (the owner's calls)

Each is drafted to its recommendation. Merging this pull request without an answer takes the drafts.

### 1. Is addition 2 built?

- **A (drafted): yes, after addition 1, in a pull request of its own.** Example: an issue filed for 13.1.7 and triaged when 13.1.11 is out says so itself. Cost: the reporter learns the tags, five documents get new figures, and fewer entries fit (928 where 1,291 did; the catalogue has seven definitions).
- **B: no.** Req 6.75 and 6.56 go back to their wording of 2026-12-25 before this merges, and phase 2 goes. `sca` works as specified without it.

Why A is drafted: the request names both. It is the weaker of the two, and B loses only an explanation.

### 2. The notice of a pull request's own build

`build.yml` writes the same notice for the image a pull request builds. Req 6.77 asks for the published images alone.

- **A (drafted): both use the one script.** The text is the same in both places and one suite holds it.
- **B: `build.yml` keeps its copy.** Nothing outside the criterion changes, and two forms of one notice stand side by side.
