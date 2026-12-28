# triage/ — CVE triage lane (Req 6)

Scan findings become **recorded, portable decisions** here, so vulnerability
handling is auditable instead of anecdotal. Two mechanisms feed it: the PR scan
gate (below) and the daily rescan cron (task 7.2).

## `vex/` — OpenVEX statements

`vex/*.openvex.json` are [OpenVEX](https://github.com/openvex) documents authored
with `vexctl` (task 7.3) and attached to the affected images as attestations via
`cosign attest`. Each says a specific CVE is (typically) `not_affected` for a
specific product, with a justification — the portable, machine-readable form of
"we looked at this and here's why it doesn't apply."

What you write here is source, and no scanner reads it as it stands:
`scripts/compile-vex.sh` compiles it for each image digest the pull-request
scan gate, the release and the daily rescan scan, and Trivy reads only that
compiled document (see "What you write here is source" below). The directory
started empty, and nothing is excused until a triage decision is made; it now
holds this catalogue's own decisions, which a fork deletes rather than
inherits (the manual's forking notes say how).

## `accepted-risk/` — time-boxed exceptions (Req 6.7–6.12)

`accepted-risk/<image>.yaml` is where a finding that is **real, reachable, and
not fixable by us** goes. It is a native Trivy ignorefile, handed to the same
scan as `--ignorefile`. `<image>` is the name of the definition's directory
under `image/`, not the repository it publishes to: the compat variant's file
is `valkey-compat.yaml`, although its image is published in the valkey
repository.

It exists because risk has four treatments and VEX can express none of them:

| Treatment | What it means here | Mechanism |
|---|---|---|
| **Avoid** | Don't ship the vulnerable component at all | image definition change — the strongest move, and the one most often skipped |
| **Mitigate** | Patch or bump past it | version-bump PR (Req 6.5), or the frontend's Go bump action |
| **Transfer** | Upstream owns the fix; we wait | `accepted-risk/` with `treatment: transfer` + the issue |
| **Accept** | Real, reachable, shipping anyway | `accepted-risk/` with `treatment: accept` |

`not_affected` is absent from that table on purpose: it is not a treatment. It is
the claim that there was never any risk here to treat.

**The split is by question, and it is the whole point:**

> **VEX answers "does this apply?"** — a claim about the artifact. Evidence-backed,
> attested to the image, no expiry, and a service to whoever runs it.
>
> **`accepted-risk/` answers "what are we doing about it?"** — a decision about our
> exposure. Published in the same attested document as **`affected`**, never as
> `not_affected` or `fixed` (Req 6.8), it **suppresses nothing**, and it **expires**.

Publishing the first excuses a finding. Publishing the second as `not_affected`
would tell every downstream consumer that a vulnerability does not apply to them
because *we* decided to live with it; published as `affected`, it tells them the
truth: it applies, here is the treatment, the upstream issue, the binaries and
the date it expires (Req 6.38). Transfer gets no separate file: while waiting on
upstream we are still carrying the risk, so it is an acceptance with an external
owner. Issues and clocks run over the **supported set**, the digests each
definition's current `tags:` reference; a superseded digest keeps its daily
scans and its attested document and holds no issues.

### Why the expiry is load-bearing

An acceptance without one is indistinguishable from an unfixed bug. `expired_at`
is the first day without coverage: Trivy stops honouring an entry at midnight UTC
at the start of that day, silently, with nothing logged, and the day before is the
last covered day (the owner's decision of 2026-12-01: the lint, the tier check and
the compiler read the day as Trivy does, through `expired()` in `scripts/days.py`).
From that day the finding reappears, the gate goes red (Req 6.9), the compiled document carries it
as `under_investigation` naming the lapse with its original first-seen time
(Req 6.41), and somebody has to decide again.
**Risk acceptance decays back to un-triaged on its own.** That is why the ceiling
is the policy file's largest ceiling from `decided_at` (`scripts/lint-accepted-risk.sh`, reading `catalogue-policy.yaml` `triage.ceilings`: 90 days for HIGH, 30 for CRITICAL, 14 for anything CISA lists as exploited, enforced per finding by `scripts/check-exceptions.sh` in the gate and the rescan) and why the daily rescan reports
anything within the policy's warning window of lapsing (Req 6.10).
`validate` bounds every entry by the
largest ceiling; the PR gate and the daily rescan hold each entry to the
tier its finding actually earns in the scan report, re-checking KEV every
day, and fail on a breach by name (Req 6.50, 6.51). If the KEV feed is
unreachable the check does not run and the PR or rescan fails closed
(Req 6.59, 6.60). A file that downloads but is not the catalogue is the same
case: its `vulnerabilities` must be a non-empty list and the feed's own
`count` must equal the list's length, or the file is refused by name.

### Authoring an exception

```yaml
# triage/accepted-risk/grafana.yaml (an entry as it stood until 2026-12-10, quoted whole; comments added)
vulnerabilities:
  - id: CVE-2026-78667
    purls: ["pkg:golang/stdlib"]                  # versionless, survives rebuilds
    paths: ["usr/share/grafana/bin/grafana"]      # THE binary this decision covers
    treatment: transfer                           # accept | transfer
    owner: mm-weber
    issue: "https://github.com/grafana/grafana/pull/134622"  # required for transfer
    ref: "LOG.md#transfer-the-server-binary-four-findings-waiting-on-1318"  # where the reasoning lives
    blocked: "avoidance would remove Grafana from the Grafana image. Remediation
              is closed to us: the definition repackages the official release
              tarball, so no fetch-phase bump or toolchain change reaches
              bin/grafana. net/http.parseRange and its callers are present in
              the symbol table, which forbids not_affected (Req 6.14). Fixed
              upstream on release-13.1.8 (Go 1.26.9, #134622), not released"
    statement: "transfer: waiting on grafana 13.1.8, whose release branch carries Go 1.26.9 (grafana/grafana#134622)"
    decided_at: 2026-10-13                        # the clock starts here (Req 6.7)
    expired_at: 2026-12-12                        # the first day without coverage; at most decided_at + the tier's ceiling, enforced
```

- **The filename is the scope.** One file per image, so accepting a finding for
  `grafana` never silently covers `cert-manager` — whose exposure to the same
  module is a separate question nobody answered. The file is named after the
  definition's directory, and two definitions that publish to one repository
  keep two files: `valkey.yaml` never covers a digest `image/valkey-compat`
  built, and `valkey-compat.yaml` never covers one `image/valkey` built. The
  gate and the release know the definition they build; the daily rescan reads
  it from each digest's build record (below).
- **`paths:` is the binary scope, and it is required.** The same CVE in two
  bundled binaries is two exposures, owned by different upstreams, so it is
  two entries, and two entries sharing an id may not name the same path.
  Globs work and are needed (the arch suffix differs per build); a path
  matching nothing is silent, which is why the gate reports dead entries
  (Req 6.26).
- **Two entries sharing an id carry two statements** (Req 6.25). The report of
  dead entries tells a file's entries apart by id and statement alone, so a
  second entry with the first one's statement word for word could not be told
  apart from it, and once it suppressed nothing the report would no longer
  name it. The lint refuses the second and names both by their place in the
  file. Example: the zipkin and elasticsearch plugins' entries for
  CVE-2026-78667 (retired 2026-12-10) each said what that plugin waited on; the
  second given the first one's statement fails.
- **`decided_at` and `expired_at` are plain dates,** `YYYY-MM-DD` and nothing
  more (the time rule of 2026-12-01). A value with a time of day, such as
  `expired_at: 2027-02-20 00:00:00`, is read by YAML as a datetime and is
  refused by name by the lint, the tier check and the compiler; none of them
  cuts it to its day. Before that date the tier check could not measure such
  an entry and skipped it silently. The same holds for a compat decision's
  `decided_at` and `review_by` in `chart/<name>/chart.yaml`, held by
  `scripts/lint-compat.sh`.
- **`blocked:` is the honesty field**: why *avoid* and *mitigate* were
  unavailable. Its presence is machine-enforced, its content is judged at review.
  It is what keeps this file from becoming the path of least resistance.
- **The reasoning stays in `LOG.md`.** This file carries only what the gate and a
  reviewer need.
- **Nowhere else may suppress.** Trivy reads `.trivyignore` from the working
  directory by default; a file by that name anywhere in the repo fails the lint
  (Req 6.12), because that path has no owner, no expiry and no review trail.
  Nor may Trivy's own settings: every scan starts Trivy with `--config ''`,
  `--ignore-policy ''` and `--ignorefile` naming this image's file or nothing
  (`scripts/scan-image.sh`, Req 6.70). Measured on Trivy 0.77.0 offline on
  2026-12-15: without those flags a `trivy.yaml` in the working directory is
  loaded unasked and its `ignorefile:` and `ignore-policy:` keys hide a
  finding, and so do `TRIVY_CONFIG`, `TRIVY_IGNOREFILE` and
  `TRIVY_IGNORE_POLICY` in the environment and the `.trivyignore` above; with
  them none of these does. Nor may Trivy's environment: the scan refuses to
  start Trivy while any `TRIVY_*` variable other than `TRIVY_DB_REPOSITORY`
  is set, and while `TRIVY_DB_REPOSITORY` holds anything but the policy file's
  `feeds.trivy-db`, and fails naming it (Req 6.70, 7.13, the owner's decision
  B of 2026-12-15). With the
  three flags given, `TRIVY_SKIP_DIRS`, `TRIVY_SKIP_FILES`,
  `TRIVY_IGNORE_STATUS` and `TRIVY_SCANNERS` each still emptied a report, and
  `TRIVY_VEX` applied a VEX document of its own to an image with no compiled
  one; one line in a step's `env:` block set any of them unseen by the lints
  until the workflow lint refused it (Req 7.10, the steering amendment of
  2026-12-16, the owner's option A): a `TRIVY_` or `XDG_` name, `HOME`,
  `BASH_ENV`, an exported shell function or `allexport` set anywhere a
  workflow sets the environment (an `env:` block, a container, a shell line,
  a run text, a write to `$GITHUB_ENV`) fails validation unless the policy
  file declares it. The lint reads text, so a few spellings stay beyond it
  (a name built by `eval`, a `read`, a JavaScript step); the manual lists
  them. The consumer smoke's
  published recipe runs in an empty folder, and checks the step's
  environment the same way before it runs.
  The conversion of a scan report into the image's signed vulnerability
  attestation, at release and in the daily re-attestation, starts Trivy the
  same way (`scripts/convert-vuln-report.sh`): measured on 2026-12-16, a stray
  `trivy.yaml` with `severity: [CRITICAL]` cut the signed record from 22
  findings to 6 while the scan stayed right.

## The scan gate (Req 6.1, 6.6)

Lives in `.github/workflows/build.yml`, on the pull-request path. For every image
definition a PR builds, after the image is built and loaded into the docker
daemon:

1. **Trivy** scans it over the policy file's decision aperture
   (`triage.aperture`, HIGH and CRITICAL here), reading `triage/vex/` as
   `scripts/compile-vex.sh` compiled it for this image's digest (one `--vex` per
   compiled document; Trivy never reads the folder itself) and
   `triage/accepted-risk/<image>.yaml` via `--ignorefile`, and no other input of
   Trivy's own (no configuration file, no ignore policy, Req 6.70), so a finding
   covered by either is suppressed. `--show-suppressed` keeps both in the report, and the
   summary lists them under **separate headings** — a suppression whose reason is
   "we decided to live with it" must never read as "it does not apply".
2. **Grype** runs as an independent **second opinion** — different DB and matcher
   — whenever a `CRITICAL` remains (a convention; its criterion, Req 6.6, was
   retired 2026-08-26 for the declared consumers, Req 9.11 to 9.13).
3. **Each exception is held to its tier** against the KEV feed (Req 6.50): an
   entry past the ceiling its finding earns, or a feed that cannot be read
   (Req 6.59), fails the PR by name.
4. The gate **fails the PR** if any `HIGH` or `CRITICAL` survives suppression
   (Req 6.1). Trivy and Grype reports are attached as workflow artifacts, and the
   counts are written to the job summary.

Clearing a red gate means making a triage decision, not silencing the scanner.
Four ways, in order of strength — the gate's error message names all four:

- **avoid** → drop the vulnerable component from the definition. Nothing to
  suppress afterwards, because nothing vulnerable ships.
- **fix exists** → a version-bump or rebuild PR (Renovate usually opens it).
  The pull request names each cve issue the rescan filed for the finding by its
  number, in its description or, on a pull request Renovate opened (Renovate
  rewrites its own descriptions), in a comment, and never with a closing
  keyword: GitHub then lists the pull request on the issue's page, and the issue
  still closes only on the rescan's evidence (Req 6.5, 6.52 to 6.54). Example:
  #122, the x/crypto bump, names #112 in its description. A cve issue filed
  from batch 3's pull request A on asks for this in its checklist's third box;
  an older one keeps the earlier wording, since the rescan rewrites only an
  issue's EPSS and KEV rows.
- **not-affected** → author an OpenVEX statement under `vex/` (task 7.3) and
  record it in `LOG.md`; the next scan suppresses it.
- **real, and none of the above** → a time-boxed entry in `accepted-risk/`, with
  an owner, a reason the stronger treatments were unavailable, and an expiry.

Reaching for the last one before ruling out the first two is the failure mode
this lane is designed to make visible, which is what `blocked:` is for.

Avoid has a whole-image form: deactivating the definition
([Part IV of the user manual](../docs/user-manual.md#deactivate-a-definition)) stops every new build while its
published digests keep their scans, attestations and statuses.

## Reachability evidence (govulncheck)

Trivy and Grype answer "is this module linked?". `govulncheck -mode=binary`
reads the binary's function table and answers a finer question: "is the
vulnerable function *compiled in*?", as a copy of its own or as an inlined
copy. It measures no call: whether a present function runs is the question of
the caller clause below (Req 6.14). On a stripped binary govulncheck alone
names every function the advisory lists as found, so the step first gives the
binary back the one symbol it needs, `go:func.*`, at the address the runtime's
own module record holds (`triage/rescan/cmd/gofunc-address`,
[ADR 0007](../docs/decisions/0007-go-function-presence.md)); govulncheck then
reads it as precisely as a binary that keeps its symbol table. A binary the
step cannot read that way, for example one built by a Go release whose layout
the step does not know, is not measured and fails the evidence gate by name
(Req 6.16). It runs on every PR build over every Go binary in the linux/amd64
image: every ELF file of the exported filesystem, found by its first four
bytes whatever its size (`scripts/go-candidates.sh`), that `go version -m`
reads. For example, a Go helper of 800 KiB was never tried while only files
over 1 MiB were; it is now, and a text file named `grafana` is not, because
it does not start with the ELF bytes. The arm64 image is built from the same
source at the same module versions and is not run through govulncheck: a
pull request builds linux/amd64 only (finding F21; arm64 on pull requests
was not taken, because QEMU builds would slow every image pull request for a
rare per-architecture difference).

Its **findings** are non-gating (evidence, never a second gate; Req 6.13).
That the evidence exists is gated: the step "govulncheck evidence gate
(Req 6.13)" fails the leg by name when govulncheck did not install after
three attempts, the image filesystem could not be exported, the ELF files
could not all be listed, a Go binary produced no output (finding F21,
2026-12-02), the scan could not read a Go binary precisely (Req 6.16), or a
notice on a Go binary could not be written (Req 6.77). For example, a listed function present in grafana's binary leaves
the pull request green and shows in the table below; a govulncheck that crashed
on that binary turns it red, naming the binary. The JSON govulncheck wrote
per binary is uploaded with the scan reports (`gv/` in the
`scan-<image>` artifact, per Go binary its extract, its scans and any refusal, with the report), so the evidence outlives the run. The table's
answer column carries the rules:

| Answer | Meaning | Consequence |
|---|---|---|
| listed functions present | A function the advisory lists is compiled into this binary, as a copy of its own or inlined; the row names each. Presence is not a call | **Forbids** `not_affected` / `vulnerable_code_not_in_execute_path` for this image unless the log shows every call into it in code the image's entrypoint never runs (Req 6.14, the caller clause; evidence kind `callers`) |
| package present, no listed function | A listed package is in the binary, none of its listed functions | Citable evidence for a `not_affected` statement (Req 6.15; evidence kind `govulncheck`) |
| no listed package present | None of the listed packages is in the binary: a measured absence | Citable evidence for a `not_affected` statement (Req 6.15; evidence kind `govulncheck`) |
| not measured, with its reason | The advisory names no function, the binary could not be read precisely, or a hand-written entry's names could not be checked at the binary's module version | Never citable as evidence (Req 6.16) |

The caller clause at work: CVE-2026-100352's vulnerable code, kin-openapi's
JSON Schema 2020-12 validator, is present in grafana's server, and the switch
that turns it on sits only in a function nothing calls (LOG 2026-10-23), so the
`not_affected` statement stands. The clause refusing: the drill's
`ParseUnverified` was present and `/whoami` called it (LOG 2026-10-18), so the
finding was accepted, never `not_affected`.

## `go-advisories/`: hand-written Go advisories (Req 6.69)

An advisory whose entry in Go's vulnerability database is missing or names
no function gets one file here, an OSV record in the form of Go's database,
`<id>.json` with the id `x_DHC-<year>-<number>`. Without a function list
govulncheck reports every function of the module it finds: 1,353 of
openfga's in grafana's server for GO-2026-7047. The entry names the
functions the fix changes, the fix as a reference of type FIX, and the
version whose source they were read in (`functions_read_at`). Example:
`x_DHC-2026-137181.json`, openfga's seventeen functions from fix 9b420733,
read at v1.18.3.

Validate holds the form (`scripts/lint-go-advisories.sh`) and checks every
name in the module's source (`triage/rescan/cmd/advisory-functions`): a
misspelt name would read as "absent" in govulncheck, without a word.
`scripts/go-advisories-db.sh` writes the folder as a database of its own.
The build's govulncheck step asks govulncheck's own database and that one
for every Go binary, and the report joins the two by alias: where Go's entry
names functions, its row names the folder's file to delete (ADR 0007, the
amendment of 2026-12-15).

## The daily rescan (Req 2.22, 6.3, 6.42 to 6.57)

The scan gate only sees a CVE at PR time; new advisories land against already-
published images every day. `.github/workflows/rescan.yml` runs on a daily cron
(and on demand) and closes that gap:

1. **Enumerate and scan.** Every tag-referenced digest of every catalogue
   repository, every platform manifest by its own digest (Req 2.22), with the
   aperture the policy file declares, honouring `triage/vex/`, compiled per
   digest as for the gate, and `triage/accepted-risk/`, and keeping what they
   suppressed in the report (`--show-suppressed`, Req 6.55). Without the
   ignorefile the cron would refile an accepted finding every day; the expiry,
   not the silence, ends it.
   Which exception file applies to a digest is decided by the definition that
   built it, and the repository's name does not say that: `image/valkey-compat`
   publishes to the valkey repository. The rescan reads the definition from
   the build record the digest's index carries, per platform
   (`scripts/definition-of.sh`; finding F25, 2026-12-01), and applies
   `accepted-risk/<definition>.yaml` to that definition's digests only, in the
   scan, in the compiled document and in the tier check. Every platform of
   the index has to carry a record and all have to name the same directory.
   The tier check fails by name when a day's scan report cannot be paired
   with a definition through its compile report, or when a report it needs
   cannot be read or is not an object. A digest whose definition cannot be
   read is not scanned under a guessed name: it is named, counted as
   unscanned and fails the run
   ([the manual](../docs/user-manual.md#which-definition-a-digest-belongs-to)).
2. **Attest and re-attest.** Today's report replaces the attested one on
   each platform manifest (`cosign attest --type vuln --replace`, Req 6.42)
   when its findings changed or the attested one is `triage.report_max_age`
   old (7 days); otherwise the attested one is kept. The
   document is compiled again from source, exceptions, today's reports, the
   previously attested document and the open-issue map (Req 6.37); when its
   statement set differs, or a digest carries a number of OpenVEX attestations
   other than one, it is re-attested with `--replace` on the digest and every
   platform manifest (Req 6.43, 6.44; ADR 0004). `scripts/reattest.sh`.
3. **The issue lifecycle over the supported set** (Req 6.52 to 6.57;
   `cmd/rescan-lifecycle`). An open `cve` issue closes when its finding is
   absent, reported or suppressed, from every supported digest's report, with
   the label the attested CycloneDX SBOMs justify (`resolved:fixed` only when
   the scanner, asked again, still reports the finding on the recorded version
   and on no version those images hold, Req 6.78, and none of those versions was
   reported on an earlier day, Req 6.79; `resolved:removed`, else `resolved:absent`
   naming the scanner and database versions, also where the record of earlier days,
   `seen-versions.json` on the status branch, does not reach back), or when it is covered wherever listed (`resolved:accepted`,
   `resolved:not_affected`, `resolved:fixed`, the weakest grade first, naming
   the covering artifact). A closed issue reopens, history intact, when its
   finding is reported again on a supported digest. A digest with a platform
   manifest unscanned (a failed scan, or a failed VEX compile of its digest)
   blocks every close. The
   comment states evidence, never a decision (Req 6.54). It is short: the whole
   evidence is a file, `evidence/<issue number>.json`, committed with the status
   data, and the comment links it. A job of its own applies the closes and
   reopens after that commit (`scripts/lifecycle-apply.sh`, Req 6.72).

   `triage/control-pairs.cdx.json` holds the 13 known questions the scanner has
   to answer as recorded before it is asked about any close: for each kind of
   package whose versions are read (Go's standard library, Go modules, apk, npm)
   an affected and a fixed version, each with what is expected,
   `reported <id>` or `silent <id>`. Change it in two cases, by pull request: a
   pair no longer answers as recorded (the rescan's step is red and names it),
   or a further kind of package is to be read, which needs its pattern in
   `readableVersion` (`rescan/control.go`) and both of its pairs. Until then a
   package of another kind shows no fix and its issue closes `resolved:absent`
   ([the manual](../docs/user-manual.md#what-resolvedfixed-rests-on)).
4. **New issues.** Findings not tracked by a `cve` issue, open or closed
   (Req 6.65, finding F76: a closed issue's finding is reopened by the
   lifecycle on an attested day, never filed again), are enriched
   with **EPSS** (FIRST.org) and **CISA KEV** status and filed one **issue per
   finding id**, a CVE or a GHSA advisory (Req 6.3; `cmd/rescan-report`,
   filed by `scripts/file-cve-issues.sh`, where an issue that is not opened
   stops none of the others, Req 6.76),
   carrying a `<!-- rescan-cve: <id> -->` marker, the durable identity the
   lifecycle reads back. The issue's table holds the severity, the EPSS cell,
   the CISA KEV cell and the affected images: each repository once per full
   release tag, for example `grafana:13.1.11-alpine3.23` behind its registry
   path, sorted, without digest, as many as fit a body of 60,000 bytes, the rest
   counted in a second row, `Images left out` (Req 6.75). An issue with such a
   row closes on absence as `resolved:absent` only. The EPSS cell is the score with
   its percentile, `n/a` when FIRST.org has none for the CVE,
   `n/a (no CVE id; EPSS scores CVEs only)` for a GHSA id, or
   `unavailable (lookup failed on <date>)` when the lookup failed that day.
   The KEV cell is `no`, `yes (listed <date>)`, or plain `yes` when the
   catalogue entry carries no date. A **Grype** second
   opinion runs on each CRITICAL being filed (a convention, Req 9.11 to 9.13).
   Before the day's issues are built, the cells of the issues already open
   are brought up to date in place: the KEV cell of every open `cve` issue
   from the day's catalogue, and an EPSS cell that says `unavailable` once a
   lookup answers that asked for its id (`cmd/rescan-report --refresh` with
   `--asked`, the ids sent that day). An open issue whose finding was not in
   the day's supported reports was not asked, so its cell stays as it is
   until its id is asked again: turning it into `n/a` would claim a "no
   score" nobody looked up. A scored EPSS cell is never rewritten.
5. **The clocks.** For every finding on a supported digest, first seen and
   decided from the attested statements and fixed as the first day absent from
   every supported digest of its repository, carried forward from the
   previously published data (Req 6.46; `cmd/rescan-status`), written as one
   file per definition and an index, uploaded as the `catalogue-status`
   artifact and committed by a job of its own to the branch `status-data`,
   where the next rescan reads them (Req 6.47, 6.67). The month's "Catalogue
   status YYYY-MM" issue is a bounded summary of them: the counts, the first
   undecided findings and the links (Req 6.66; finding F72). A
   month's first status opens that month's issue from the previous status's
   open findings, then comments "Closed at the monthly rollover; continued
   in #NEW" on the previous issue and closes it (#151, from before F72, is
   retitled "Catalogue status (legacy, to YYYY-MM-DD)"). The issue is looked
   up through `scripts/status-issue.sh`, in GitHub's plain list of the
   issues, open and closed (every page, oldest first, no title, label or
   search involved), by the marker in its body and a month marker: a lookup
   that still fails after its retries fails the step, it is never "no
   status issue yet", and what it cannot answer (two issues for one month,
   the month's issue closed) is refused by name. A status branch that cannot
   be read, or an index naming a missing file, stops the status the same way;
   only a run that finds no branch reads the issue's JSON block, once, and
   leaves that issue untouched. The data's `generated_at`
   is the time of the build in UTC to the second; the day the clocks count
   from is a separate date.
6. **Invariants** (Req 2.21, 2.24, 6.44, 6.45, 6.51): visibility, the admission
   proof, exactly one OpenVEX attestation everywhere, exceptions against
   current severity and KEV. Any failure fails the run.

The decisions are pure, unit-tested Go in **`triage/rescan/`**: `BuildIssues`,
`Lifecycle`, `BuildStatus`, data in and data out, so the correctness of an
unattended cron that opens, closes and reopens issues is covered by tests, not
trust. The workflow is the I/O around them (scan, fetch feeds, verify
attestations, list and edit issues). A failed scan is skipped and counted, so
every other image still gets its run, and the job's last step then fails the
run naming each platform manifest that was not scanned. A VEX compile that
fails is treated the same way for its whole digest: the failure is named,
none of the digest's platform manifests is scanned (without its VEX the scan
would show every decided finding as open again), and each is recorded and
counted like a failed scan. A read that still
fails after its retries (the previous OpenVEX document, the open issues, the
status issue, the status branch) fails
by name and is never taken for an empty answer. The two feeds fail
differently. Without a usable KEV catalogue (an outage, or a file without its
list) the run fails: no tier is evaluated, no issue is filed or edited and no
status is published, because "not listed" would be a claim nobody checked.
An EPSS lookup that still fails after its retries degrades by name
(`scripts/epss-lookup.sh` follows redirects and retries every kind of
failure; an answer whose `total` is larger than the rows it holds, cut by
the API's page size, is incomplete and counts as failed): the issues are
filed with the cell `unavailable (lookup failed on <date>)`, the run warns,
and a later run whose lookup asks for the id fills the cell in. A Sigstore blip on a write is
tried again, three failures are a failure.

The cron also **reports every accepted-risk exception that has expired or expires
within the policy's warning window** (Req 6.10; 14 days as declared), reusing `scripts/lint-accepted-risk.sh`. The lint
reads `expired_at` as Trivy does, as the first day without coverage, so the notice lists an entry as lapsed on the same
day the gate counts its finding; the warnings before it count down from 14 to 1, and "1" is the last covered day. Until
2026-12-01 the lint kept an entry live through its `expired_at` and the two disagreed for that one day.
Expiry happens with *time*, not with a commit, so the cron announces it, on each
day of the warning window before. From `expired_at` on, the first day without
coverage, the lapse is more than a notice: validate's exception lint fails every
pull request, whatever it changes, until the entry is decided again or removed,
and a pull request that builds the image also fails at the scan gate, because
the finding counts as uncovered (Req 6.9). A lapse reddens unrelated pull
requests on purpose: an acceptance that runs out must not go unnoticed.

Each filed issue is a triage decision waiting to happen — resolved exactly as a
red gate is: avoid, fix, an OpenVEX statement under `vex/` (+ a `LOG.md` entry),
or a time-boxed entry in `accepted-risk/`. Nobody closes it by hand: the next
rescan closes it on the evidence the decision produced, and names that evidence.

## `revocations.yaml`: the revocation record (Req 9.5 to 9.7)

One entry per revoked digest: image, digest, reason, the replacement digest
or `none` with the move taken (`delete-version` or `tombstone`), the GHSA
advisory link and the date. Its shape is `revocations.schema.yaml`, checked
in validate (Req 9.6); nothing is ever removed from the list. The record
drives the mechanics: the daily rescan fails by name while any catalogue tag
still references a recorded digest (`scripts/check-revocations.sh`,
Req 9.7), and the status data lists every entry, the status issue the newest. How an entry gets here,
and what GHCR can and cannot do about a tag, is
[Revoke a digest](../docs/user-manual.md#revoke-a-digest) in the user manual.

## `LOG.md`

Dated, human-readable decisions: *finding → evidence → outcome → link*.

**The link is mechanical (Req 9.18).** `scripts/lint-log-anchors.sh` holds
that every exception's `ref:` and every source statement's citation in its
`status_notes` resolves to a heading here, and that every decision carries
one; validate fails naming the record otherwise. Two citation forms:
`LOG.md#<slug>`, the heading's GitHub anchor (lowercased, punctuation
dropped, spaces to dashes, so an em dash between spaces becomes a double
dash), and `LOG.md <YYYY-MM-DD>`, a day heading of that date. Rename a
heading and the lint names every record that pointed at it.

It records **every** outcome, not just the excused ones, including retractions,
because the three
things people conflate have to stay apart:

| Outcome | Means | Where it goes |
|---|---|---|
| `not_affected` | The vulnerable code cannot execute here | OpenVEX statement + `LOG.md` |
| prioritisation | Real, but low EPSS / not KEV, so it waits | `LOG.md` only |
| accepted risk, transfer | Real and reachable; we ship anyway, for a bounded time | exception under `accepted-risk/` + `LOG.md`, with an owner; published as `affected` |

Only the first is a hand-authored VEX statement, and the lint refuses any other
status under `vex/` (Req 6.39), with one exception: an `under_investigation`
that corrects an earlier claim ([correcting a claim](#correcting-a-claim)). Writing "low risk" or "we accept it" into a
VEX as `not_affected` is **VEX-washing** — it launders a business decision into
a machine-readable claim of technical inapplicability, and every downstream
consumer inherits it. EPSS and KEV order the queue; they never justify a status.

The published document still says something about every known finding
(task 10.2). `scripts/compile-vex.sh` reads the attested scan report and the
exception file and adds, for each unexpired exception the report lists as
suppressed, an `affected` statement whose action statement carries the
treatment, the statement text, the upstream issue, the binaries and the expiry,
with `action_statement_timestamp` from `decided_at` (Req 6.38). An expired
exception (the newest report's UTC day is its `expired_at` or later) compiles to nothing, and the finding it named, reported again, is
`under_investigation` with a note naming the lapse (Req 6.41). A statement the
compiler wrote before keeps its `timestamp` as first seen and records a change
in `last_updated` (Req 6.40). None of that is coverage: Trivy suppresses only
`not_affected` and `fixed`, and the gate counts only those (Req 6.35).

A statement answers for the packages it names and no further. A `not_affected`
or `fixed` statement scoped by subcomponents to one package leaves the same
CVE id on another package of the image an open question: the compiler still
publishes that finding as `under_investigation`, or as `affected` where an
unexpired exception names it (Req 2.12, 6.38). A statement answers for the
whole CVE id only where one of its products names no subcomponent, and the
lint refuses those in source (Req 6.19). First seen is carried forward per
package as well: a package reported for the first time is first seen that
day, whatever another package's statement under the same CVE id says, and a
package that only moves to another version keeps its date. The one fallback
is a previous statement that names no package: it is about the finding as
such and hands its date on.

The status has one row per repository, CVE id and package, so each package
has its own clock and its own statement on the row (Req 6.46). The package
is the purl without version, qualifiers and subpath, the same rule the
compiler uses for first seen; `triage/rescan/testdata/package-identity.tsv`
holds the cases both sides are tested against.

- A second package found under a decided CVE id is a new row, open since its
  own first day. The decided package's row is untouched.
- A decision withdrawn turns that package's row undecided from its published
  first seen: against the row published before, first seen is always the
  earlier of the two dates.
- First seen is the earliest timestamp among the package's statements, inside
  a document and across the supported digests carrying the package.
- Where statements for one package disagree (one entry per binary, or two
  digests), any open statement makes the row undecided and publishes the
  earliest open one; among decisions the weakest answer is shown: `affected`
  over `not_affected` over `fixed`. Across digests the decided date is the
  latest, because a row is decided once its last digest is.
- A finding whose report names no package has a row without one, answered
  only by a statement that names no subcomponent.

Rows published before this rule carry no package. On the first run that
finds its id on a package, such a row hands its first seen to every package
found under that id that has no row of its own yet, and is replaced by them,
so no clock restarts and no fix date is invented. Where an id sits on two
packages that day, both take the old date. A row whose id is absent stays as
it is, without a package. A finding the report itself gives no package keeps
a row of its own: it hands nothing on, and reads fixed when it leaves.

## Authoring a statement

Verified recipe — the product identifier is the usual silent failure, because
getting it wrong means the statement simply never applies and nothing says so:

```bash
vexctl create \
  --product="pkg:oci/<image>?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2F<image>" \
  --subcomponents="pkg:golang/<vulnerable/module>" \
  --vuln="CVE-…" --status="not_affected" \
  --justification="vulnerable_code_not_in_execute_path" \
  --impact-statement="why the code cannot execute here" \
  --file=triage/vex/CVE-….openvex.json
```

**An execute-path statement names its evidence kind (Req 6.14, 6.15;
finding F22).** A statement with
`--justification="vulnerable_code_not_in_execute_path"` claims the vulnerable
code never runs in this image, and the claim is only as strong as what was
measured. So the `LOG.md` entry it cites carries a line
`Evidence kind: <kind>`, one of four kinds:

- `govulncheck`: the govulncheck step's report (Req 6.13), read on the
  shipped binary, shows every function the advisory lists absent: "package
  present, no listed function" or "no listed package present" in
  [the table above](#reachability-evidence-govulncheck). The JSON
  is in the pull request's `scan-<image>` artifact (`gv/`, with the report).
- `callers`: a listed function is present, and the entry shows every call
  into it, with the code that holds the call and why that code never runs in
  this image (Req 6.14, the caller clause above).
- `function-table`: the binary's own tables (the pclntab function and file
  table, the symbol table, a disassembly), read with a named instrument or
  script, show the vulnerable functions absent or never called. The five
  statements written before the step read stripped binaries precisely carry
  it; since then it is the kind for a hand reading of a binary the step cannot
  read, not for a new statement on a binary the report measures.
- `structural`: what the image runs, its shipped entrypoint against the
  advisory's affected component, shows that component is never started. It
  holds for every version and measures no binary.

Where an entry names both an instrument and a structural basis, the kind is
the instrument: it says what was measured. The line sits anywhere in the cited
section (its heading down to the next heading of the same or a higher level;
for a dated citation, that day's section), or anywhere in the log as
`Evidence kind (<CVE id>): <kind>`, the form a later entry uses for a
statement whose own entry predates the rule (entries already written are not
edited). `scripts/lint-log-anchors.sh` refuses by name a statement with this
justification whose kind is missing or not one of the four; other
justifications are not asked. It also refuses such a statement when no section
it cites names the statement's CVE id, or an advisory id (`CVE-`, `GHSA-`,
`GO-`) in the `aliases` list of its `vulnerability` (finding F66), naming the
citation and the CVE; a citation of the log's title, whose section is the
whole file, names nothing. It reads that the section names the CVE, not that
it is about it: that stays with the reviewer. The lint checks that a kind is named, not that
the measurement behind it is right: that stays with the reviewer (Req 6.14,
design Decision 7), who now has the kind and the uploaded govulncheck JSON in
front of the review.

For example, the statement on CVE-2026-100349 cites
`triage/LOG.md#2026-10-21-not-affected-cve-2026-100349-the-grafana-server-links-no-response-validator-287`.
That entry predates the rule, so the entry of 2026-12-02 carries
`Evidence kind (CVE-2026-100349): function-table`: the pclntab function and
file table, read with `debug/gosym` by
`triage/upstream/checks/grafana-kin-openapi-symbols.sh`, show the package
absent from the server, and govulncheck had no report for the CVE. A new entry
writes the bare line `Evidence kind: function-table` in its own section.

**A measured claim cites one report per platform (Req 6.74).** A compiled
statement is attached to every platform manifest of its image (Req 6.29), and
the binary built for linux/arm64 is not the one built for linux/amd64. So a
statement with this justification whose kind is `govulncheck`, `callers` or
`function-table` cites one report for each platform of each published image
its products name. The reports are the ones its own pull request makes: the
legs "functions of published `<image>:<tags>` (`<platform>`)" of `build.yml`
read every platform manifest the statement names (Req 6.73) and print each
report in their summary under a heading. The same leg's notice names every
advisory of the report with its aliases and answer (Req 6.77), so whoever
writes the claim can check it through GitHub's API; the citation stays the
report's heading. A cited report is one line of the log
that holds the run's number and that heading:

```text
- run 51615086375, Go functions: ghcr.io/mm-weber/dhc/grafana:13.1.11-alpine3.23 (linux/amd64, sha256:86773a174c5f2623735b03364630f730353cd7d987595e0d075aed5910812698)
- run 51615086375, Go functions: ghcr.io/mm-weber/dhc/grafana:13.1.11-alpine3.23 (linux/arm64, sha256:04dc43e5381d0c87e756a968c0a98d5a10dd66844b808621b4b7965f0a7f55da)
```

The order of work follows from that, since a run has no number before it ran:

1. Push the statement and its entry. Validate is red at "VEX statement LOG
   citations (Req 9.18)" and names each report it misses, while the build's
   legs read the images.
2. Copy each leg's heading from its summary and write one line per platform,
   with the run's number (`run <number>`, the number in the run's address)
   on the same line, before the heading or after it.
3. Push again.

What `scripts/lint-log-anchors.sh` reads:

- **Which reports.** One per product and platform. The platforms are the
  ones under `platforms:` in the definitions that publish the product's
  image. The repository in the heading is the product's `repository_url`.
  For a product at a version, the heading's tags hold that version. A product
  without a version claims every tag, and tags move with each release while a
  recorded statement does not, so any report of that repository on that
  platform counts.
- **Where the line stands.** In a section the statement cites, or anywhere in
  the log on a line that also names the statement's CVE id, or an alias the
  statement lists. The second place is for a report read later, such as the one a statement needs on the day its
  definition gains a platform: a published statement and a written entry are
  not edited, so a later entry carries the line, as a later entry carries
  `Evidence kind (<CVE id>): <kind>`.
- **Who is not asked.** A statement whose only kind is `structural`, which
  measures no binary. A statement recorded before 2026-12-24, the rule's day,
  by its own timestamp read in UTC: it is kept as recorded (Req 6.22). Other
  justifications.
- **What is refused beside a missing report.** A product that no definition
  publishes for a platform, because nothing could be asked for it. A tag
  nothing is published under yet has no report either (the legs say
  `not measured`), so a measured claim is not recorded for it: the finding
  is decided by a time-boxed exception in that pull request and by a statement
  once the version is published.

The lint holds that a report is cited for each platform, not that the report
shows what the claim says: that stays with the reviewer, who follows the run
to the report.

- **What you write here is source. A scanner never sees it.** `scripts/compile-vex.sh`
  renders these documents per build: it replaces the product version with the
  digest of the image being scanned (Req 6.29) and drops any statement scoped to
  a tag that build is not (Req 6.30). Write the tag; the compiler writes the
  digest.

  That split exists because the two forms cannot be the same string. Trivy builds
  its product identifier from the image's **RepoDigest**, so a tag matches
  nothing — measured, one real finding, one statement each:

  | Product identifier | Status | Suppressed |
  |---|---|---|
  | `pkg:oci/grafana@13.0.4-alpine3.23` | `fixed` | **no** |
  | `pkg:oci/grafana@sha256:b6987eb…` | `fixed` | yes |
  | `pkg:oci/grafana` | `fixed` | yes |
  | `pkg:oci/grafana` | `not_affected` | yes |

  ```
  triage/vex/ (source)          compile-vex.sh (per build)      what the scanner gets
  pkg:oci/grafana@13.1.3-…  ──► drop out-of-scope tags (6.30) ─► pkg:oci/grafana@sha256:…
  reviewable · stable in git    rewrite product → digest (6.29)  the only form Trivy matches

  every drop is recorded and reported (6.32/6.33): inert must never look correct
  ```

- **A version in the product purl is a tag, published when the claim is added,
  or nothing** (Req 6.20). A tag means the claim is about that release, and the
  compiler applies it only to a digest that carries the tag. The claim keeps it
  after a bump, when no definition publishes it any more. No version means the claim holds for every build of that
  image. A digest belongs in compiler output and never in source: nobody can
  review it, and it goes stale at the next rebuild of the same release.
- **`fixed` must carry one** (Req 6.20), because a remedy is always about
  particular versions.
- **Versionless is an argument, not a default** (Req 6.20). It claims every
  build of the image, including releases nobody has examined, so `status_notes`
  has to say why the claim survives a version change, marked with the literal
  token `version-independent:`. Which scope is right depends on the kind of
  argument, not on the status:

  | Claim | Scope | Why |
  |---|---|---|
  | "this image never starts a Prometheus server" | versionless + note | structural: as true of 14.0 as of 13.0.4 |
  | "this build does not reach the vulnerable symbol" | published tag | rests on what this release links |

  A tag-scoped claim needs no note; its scope already says what it covers. The
  note is written into `status_notes` rather than a custom field because it
  stays inside standard OpenVEX, and because a consumer reading the statement
  wants that sentence too.
- **A `fixed` product names a released version, not a build.** Prefer the
  published tag (`pkg:oci/grafana@13.1.1-alpine3.23?repository_url=…`) over a
  digest: every build of 13.1.1 carries the fix, so a digest would be wrong by
  being narrower than the claim. The lint refuses a digest.
- **No version in the subcomponent purl** either — Go module versions move on
  every rebuild, and a versionless subcomponent still scopes the suppression to
  that one package rather than the whole image.
- **A published claim is kept, not changed and not deleted** (Req 6.22).
  OpenVEX documents hold several timestamped statements and consumers take the
  latest per (vulnerability, product). VEX is additive: a version bump leaves the
  old claims as they are, at their tag, and **appends** a claim for the new tag
  where one holds (`not_affected` again, or `fixed` when the bump brings the
  fix), with a later timestamp of its own. Where none holds, nothing is appended:
  the compiler drops the old tag's claim for the new digest (Req 6.30), so the
  finding is open on the new version. The document then carries what we argued, when, and
  what replaced it; deleting the claim would leave only the outcome. Since
  2026-12-01 validate enforces it (`scripts/lint-vex-append.sh`, finding F23), on
  a pull request and on a push to `main`, against the base:
  - **Frozen:** for each statement and product, every field: the vulnerability,
    the status, the justification, `status_notes` and `impact_statement`, the
    statement's own timestamp (whether there is one, too; the document's never
    counts, because the compiler discards it), the product with its version,
    and the subcomponents. The file keeps its name.
  - **New:** a claim the base does not have carries a timestamp of its own, in
    the statement: RFC 3339 with an upper-case `T` and `Z` (or a numeric
    offset), later than every published claim about the same vulnerability and
    the same product, and of a UTC day no later than tomorrow. The same
    vulnerability is the same name in any case (the `@id` where there is no
    name; aliases are not compared). The same product is the same purl type and
    name, in any file, whatever the version and the qualifiers
    (`repository_url` included). A version it names is a published tag, one that
    a current definition of the image lists, variants included, or the version
    of a published claim about the same vulnerability and product, so a claim
    at an old tag can be followed at that tag (Req 6.20).
  - **Not at a floating tag** (the owner's decision of 2026-12-01): a new
    claim does not name a tag that moves on to later releases. grafana's
    definition lists `13-alpine3.23`, `13.1-alpine3.23` and
    `13.1.7-alpine3.23`; the first two float, because the next 13.x release
    takes them over, and a claim at `13-alpine3.23` would then cover that
    release without anyone having looked at it. So a new claim for
    CVE-2026-100349 names `13.1.7-alpine3.23`, the tag the lint's message
    names. A tag floats when another tag of the same definition carries the
    same text after the version and a version that continues it. A claim that
    really holds for every release is written versionless, with its
    `version-independent:` reason. A new claim may still follow a published
    claim at that claim's own tag, floating or not.
  - **No control character** (code points 0 to 31, or 127) in a vulnerability,
    product or subcomponent identifier: both lints refuse such a file whole. In
    a status it makes the status none of `not_affected`, `fixed` or
    `under_investigation` (Req 6.39).
  - **May go:** the claims about a repository that is in the `removed:` list of
    `catalogue-policy.yaml` and that no current definition publishes to, and the
    file with its last claim.
- **A mistake is corrected by appending**, never in place: leave the wrong
  statement, add one that says what is right, with a later timestamp. That holds for the
  texts too. Where a `fixed` or another `not_affected` is the truth, append
  that. Where the image is affected after all, append an `under_investigation`
  correction ([below](#correcting-a-claim)). A bump is described in
  [the manual](../docs/user-manual.md#carrying-a-statement-over-a-version-bump).
- Every behaviour above, the lints aside, was confirmed against Trivy before being
  written down here, not inferred from documentation.

The product-identifier rules, all lint-enforced (6.17, 6.19 and 6.20 by
`lint-vex-product.sh`, 6.22 and 6.20's published tag by `lint-vex-append.sh`):

| Rule | Why | Req |
|------|-----|-----|
| Product is an OCI purl naming an image this repo defines, with `repository_url` equal to that definition's published repository | A wrong product produces *no error of any kind*; the statement is simply inert | 6.17 |
| A product version, when present, has the form of a tag (`lint-vex-product.sh`), and that of a **new** claim is a **published tag** of that repository, a variant's tags counted, and not a floating one, or the version of a published claim about the same vulnerability and product (`lint-vex-append.sh`) | Scopes the claim to a release the compiler can look up against the build; digests never belong in source. A published claim keeps its tag after the release. A floating tag would carry the claim to releases nobody examined | 6.20 |
| `fixed` must carry a version | A remedy is always about particular releases; stated versionless it would claim every published tag carries the fix | 6.20 |
| A **versionless** product requires a `version-independent:` note in `status_notes` saying why the claim survives a version change | Versionless claims every build ever, including releases nobody examined: that scope must be argued, not defaulted into | 6.20 |
| Subcomponent purls carry **no version** | Go module versions move every rebuild; versionless still scopes to the one package | 6.19 |
| A published claim is **kept** as it is, version and texts included; a new one is appended with a timestamp of its own, later than every published claim about the same vulnerability and product and no later than tomorrow | Consumers take the latest per (vuln, product); the document then carries what was argued, when, and what replaced it. Trivy orders by timestamp, so supersession is load-bearing | 6.22 |
| A source statement records `not_affected` or `fixed`; `under_investigation` only as a correction: the identical product @id and subcomponents as an earlier claim, a strictly later timestamp, `status_notes` saying why, no justification, impact or action statement (`lint-vex-product.sh`) | Other decisions have their own lanes; a correction is the one way to take back a claim, and it has to point at exactly the claim it takes back | 6.39 |

Statements are attached to the images they name as `openvex` attestations by
`build.yml` on the main branch (Req 6.4) and re-attested by the rescan when the
compiled document changes, replacing, so a digest carries exactly one at all
times (Req 6.43, 6.44): a decision travels with the artifact and a consumer can
verify it against the digest they actually run with one `verify-attestation`.
Matching is anchored on the purl name, so a statement about `grafana` is never
attached to some future `grafana-agent`. A PR touching `vex/` builds and
rescans exactly the images its statements name, which is how a statement is
proved to suppress what it claims.

### Correcting a claim

A published claim that turns out wrong, because the image is affected after
all, is never edited and never deleted (Req 6.22). It is taken back by a later
statement, because OpenVEX is a sequence of statements and the newest one
about a product decides (measured with Trivy 0.76.1, design.md, "How Req 6.22
is held"). The owner decided it on 2026-12-01. The worked example is
CVE-2026-100349 on grafana: on 2026-10-21 we claimed `not_affected` for
kin-openapi at `13.1.7-alpine3.23`, because the server links no response
validator. Say that on 2026-12-01 a plugin turns up that does link it. The
correction is one more statement in the same file:

```json
{
  "vulnerability": {"name": "CVE-2026-100349"},
  "products": [{
    "@id": "pkg:oci/grafana@13.1.7-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana",
    "subcomponents": [{"@id": "pkg:golang/github.com/getkin/kin-openapi"}]
  }],
  "status": "under_investigation",
  "timestamp": "2026-12-01T00:00:00Z",
  "status_notes": "Correction of the not_affected of 2026-10-21: a plugin links openapi3filter, so the claim no longer holds. See triage/LOG.md#<the entry of 2026-12-01>."
}
```

What `lint-vex-product.sh` holds (Req 6.39), each rule with its own message
([troubleshooting](../docs/user-manual.md#troubleshooting)):

1. **The identical product and subcomponents.** The product @id is the claim's
   exactly, version and `repository_url` included, and the subcomponent set
   is the claim's set. Another tag is another product, so a correction at
   `13-alpine3.23` corrects nothing; a correction without kin-openapi, or
   with a second package beside it, is refused too. A versionless claim is
   corrected at its versionless product. That correction needs no
   `version-independent:` reason: the lint asks it of a claim, because a
   claim hides findings on releases nobody examined, and a correction hides
   nothing (Req 6.20).
2. **Its own, later timestamp.** Strictly later than the claim's, compared as
   instants. Only the statements' own timestamps count, never the document's,
   because the compiler discards it: a correction without one is refused by
   name, and a claim without one is no earlier claim. The claim is looked for
   where the compiler reads, in a top-level `triage/vex/*.json` (not in a
   subfolder, not in a dotfile). The same instant is refused, because Trivy
   then decides by array order. `lint-vex-append.sh` asks, as of any new statement, that it is
   later than every published one about the same vulnerability and product
   and no later than tomorrow.
3. **`status_notes` saying why** the claim no longer holds, with its
   `triage/LOG.md` citation like every statement (Req 9.18).
4. **No `justification`, `impact_statement` or `action_statement`**:
   OpenVEX allows them on `not_affected` and `affected` only.

An `under_investigation` with no earlier claim to correct is still refused:
the compiler derives that status from the scan report, nobody writes it.

**What happens then.** Both statements stay published. The compiler carries
both into the document unchanged and reads the finding as Trivy does. Every
product that survives for a build is rewritten to that build's digest, so a
consumer sees one product: for the finding (the CVE on one package), the
surviving statements whose subcomponents name that package, or name none, are
read together, and the newest of them decides. A `not_affected` or `fixed`
hides the finding, an `under_investigation` reports it; at one and the same
instant the statement earlier in the list decides (measured with Trivy
0.76.1). A correction is the newest when it is written, because
`lint-vex-append.sh` asks it to be later than every published statement
about the vulnerability and the image, so the finding is open again.

That is not the same as deleting the claim. A correction takes the answer
back in every build where it survives, from every claim on that finding, not
only from the claim it names; and it takes nothing back in a build where it
does not survive. Example: suppose CVE-2026-100349 had, beside the
`not_affected` at `13.1.7-alpine3.23`, an earlier versionless
`not_affected` on kin-openapi, and only the `13.1.7-alpine3.23` claim is
corrected:

- a build tagged `13.1.7-alpine3.23` keeps all three statements, the
  correction is the newest, and the finding is reported: the versionless
  claim hides nothing there either;
- a build of another release drops both statements at `13.1.7-alpine3.23`
  (Req 6.30), so the versionless claim is the only one left and still hides
  the finding.

So correct every claim on the finding that is wrong, here the versionless
one as well, at its versionless product: a versionless correction survives in
every build and is the newest there. In the same pull request comes the
decision that follows. Where
the finding is in the gate's aperture (HIGH or CRITICAL here), that is an
exception under `accepted-risk/`, published as `affected`, or the fix;
without one the scan gate fails the build of the image on the finding. Where
nothing else is decided, the compiler publishes the finding as
`under_investigation`, derived from the scan report, as for any open finding.
grafana is inactive, so no pull request gate builds it: the daily rescan
reports the finding, files its issue and shows it undecided.

**On the status issue and the page**, the status data reads the compiled
document the same way. The latest correction and the claims before it are not
the decision (at the correction's own instant, a claim after it in the list
counts as before it): the row reopens, read from what follows (an exception's
`affected`, or undecided). While the row is undecided the statement shown is
the latest correction, the newest statement and the one Trivy reads; only the
compiler's note on a lapsed exception (Req 6.41) is shown before it, because
it says why the finding is reported again. First seen does not restart: it stays the
earliest time among all the package's statements, the corrected claim
included. A `fixed` or `not_affected` written later than the correction is
a new claim and decides again, on the page as in the compiler.

**Grype reads the other way round.** Grype 0.120.1 takes the oldest matching
statement, so a Grype user still sees the corrected claim hiding the finding.
The owner's decision of 2026-12-01: noted in `tasks/todo.md`, no wrapper.
