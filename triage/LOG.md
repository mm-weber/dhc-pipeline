# Triage log

Dated triage decisions: finding → evidence → outcome. One entry per triage pass.
This file is the *reasoning*; `vex/*.openvex.json` is the machine-readable form
of the `not_affected` subset, and a fix-bump PR is the machine-readable form of
the `fix` subset. Everything else lives here and nowhere else — which is the
point: the findings we did **not** excuse are as much a part of the record as
the ones we did.

## Rules this log holds itself to

Only *inapplicability* justifies `not_affected`. Three outcomes get confused and
must not be:

| Outcome | Means | Where it goes |
|---|---|---|
| `not_affected` | The vulnerable code cannot execute here | OpenVEX statement + this log |
| **prioritisation** | It is real, but low EPSS / not KEV, so it waits | this log only |
| **accepted risk** | It is real and reachable; we ship anyway | this log only, with an owner |

Writing "low risk" or "we accept it" into a VEX is **VEX-washing**: it launders a
business decision into a machine-readable claim of technical inapplicability,
and every downstream consumer inherits the lie. EPSS and KEV order the queue;
they never justify a status.

---

## 2026-07-26 — first triage pass (task 7.3, Req 6.4 / 6.5)

Eight open findings from the daily rescan (issues #22–#28, #30). Sorted by what
we can actually *do*, which is a property of the image's archetype:

- **cert-manager-\*** compile from source in our own pipeline → in principle we
  can patch a vulnerable transitive dependency ahead of upstream. In practice
  that needs the frontend's bump action, not a shell step; see #28 below.
- **grafana** is a tarball repackage of upstream's prebuilt binary → its
  dependency graph is fixed at upstream's build time. We can bump the whole
  release or we can reason about reachability. We cannot patch a single module.

That asymmetry, not severity, drove every decision below.

### AFFECTED, no fix mechanism — GHSA-hrxh-6v49-42gf, `google.golang.org/grpc` v1.81.1 (#28)

*Images: cert-manager-controller, cert-manager-webhook, grafana.*

This was triaged as a **fix** and attempted as one. Both assumptions behind that
were wrong, and the build proved it — recorded here because the failed attempt
is the useful part.

**There is no upstream release to bump to.** cert-manager v1.21.0 is the newest
release (2026-07-08, checked against the releases API), and its root `go.mod`
carries `google.golang.org/grpc v1.81.1 // indirect`. Renovate is already on the
newest tag; the version-bump path is closed.

**And the dependency cannot be patched from a pipeline step.** The obvious move
for a compile-from-source image — `go get google.golang.org/grpc@v1.82.1` before
`go/build` — fails in the sandbox:

```
+ go get google.golang.org/grpc@v1.82.1
go: cel.dev/expr@v0.25.1: Get "https://proxy.golang.org/…":
   dial tcp: lookup proxy.golang.org … network is unreachable
```

**The DHI pipeline sandbox has no egress.** That is a hardening property, not a
misconfiguration: a build step cannot reach out and fetch something the
definition did not declare. Which means dependency surgery has to happen in the
frontend's *fetch* phase, and that is precisely why the catalog ships a Go bump
action instead of leaving this to `runs:`. `runs:` is not an alternative to it.

**Outcome: affected, accepted for now, tracked.** No VEX statement — grpc is
reachable in all three images (cert-manager serves gRPC APIs; Grafana's plugin
transport runs over gRPC via go-plugin), and the "we do not use xDS" argument
covers only part of the advisory. A partial-inapplicability argument is not a
`not_affected` status.

**Next mechanism to try:** the frontend's Go bump action in the fetch phase. Its
parameter schema is not primary-verified in our research notes
(`data/docker_internal_build.md` lists `go/build`, `helm/rudder`, `helm/cmd`,
`helm/package` as primary-verified; a Go bump action appears only via a
secondary source), so establishing it costs a CI round trip against the
frontend's error output. Worth doing — it is the mechanism that unblocks every
future between-releases CVE on a from-source image.

### NOT AFFECTED — CVE-2026-28377, `github.com/grafana/tempo` (#27)

Tempo's HTTP `status/config` handler discloses the S3 encryption key from a
running Tempo server's configuration. This image runs Grafana's dashboard server
(`/usr/share/grafana/bin/grafana`), which vendors Tempo as a **query-side client
library** for the Tempo datasource. It does not start a Tempo server, does not
register Tempo's status routes, and holds no S3 configuration to disclose.

**Outcome: `not_affected`, `vulnerable_code_not_in_execute_path`.**
→ `vex/CVE-2026-28377.openvex.json`

### NOT AFFECTED — CVE-2026-42151, `github.com/prometheus/prometheus` (#25)

The Prometheus server's config API (`/api/v1/status/config`) echoes an Azure
OAuth client secret from a running Prometheus server's scrape configuration.
Grafana vendors these packages for PromQL parsing and its Prometheus datasource
client. It does not start a Prometheus server, does not serve the Prometheus
HTTP API, and carries no scrape configuration — so there is no Azure OAuth
client secret in this image to leak.

**Outcome: `not_affected`, `vulnerable_code_not_in_execute_path`.**
→ `vex/CVE-2026-42151.openvex.json`

### FIX — stdlib CVE-2026-27145 / -42504 / -39822 (#22, #24, #26)

`crypto/x509` DoS via DNS SAN processing, `mime` DoS via crafted headers, and
`os.Root` symlink traversal, all in the Go **1.26.3** standard library that
upstream built Grafana 13.0.4 with.

These are not excusable. `crypto/x509` and `mime` are on the path of any TLS
handshake and any multipart request a dashboard server handles; the vulnerable
code is linked and reachable. Nor are they fixable by us: the toolchain is
upstream's build-time choice, and a repackage image inherits it. (Our own images
are unaffected — they compile with `dhi.io/golang:1.26.5`, which is exactly why
these three appear on grafana and nowhere else in the catalogue.)

**Outcome: FIX — bumped 13.0.4 → 13.1.1 in this pass (Req 6.5).** The only
lever on a repackage image is the whole release, and 13.1.1 is the first one
past 13.0.x. Whether it actually clears these three is an empirical question,
not a judgement call: the gate re-scans the rebuilt image on this PR and the
daily rescan closes the issues that disappear. Any that survive come back here
as accepted risk with an owner, not as a VEX.

The bump was forced anyway — see the integrity entry below — but it is the
right fix on its own merits.

### UNDER INVESTIGATION — GHSA-r277-6w6q-xmqw, `github.com/getkin/kin-openapi` (#30)

CRITICAL, and the one finding where the honest answer is "we do not know yet".
The advisory is a fail-open authentication bypass in `ValidationHandler.Load()`
when it defaults to `NoopAuthenticationFunc` — a *middleware misuse* pattern, so
whether it applies depends entirely on whether Grafana wires that handler as an
authenticating middleware, or merely vendors kin-openapi for OpenAPI schema
handling.

That is a symbol-level reachability question, and it deserves a symbol-level
answer. The tool is `govulncheck -mode=binary` against the shipped Grafana
binary, which distinguishes "module is linked" (all Trivy and Grype can see)
from "vulnerable symbol is called".

**Outcome: none yet.** No VEX statement, because "probably not exploitable" is
not a justification. Gate stays red on this finding until it is answered, which
is the correct pressure. See the follow-up below.

### SUPPLY CHAIN — upstream overwrote a published release artifact

Not a CVE, and the most serious thing this pass found. Six diagnoses; this is
the one that survived every measurement we could make.

Grafana publishes each release tarball at **two** paths:

| Path | Shape |
|---|---|
| per-build | `…/grafana/release/<ver>/grafana_<ver>_<build-id>_linux_<arch>.tar.gz` |
| version alias | `…/oss/release/grafana-<ver>.linux-<arch>.tar.gz` |

**The alias objects are rewritten about a day after release.** Object creation
times, from GCS metadata (`last-modified` / `x-goog-generation`):

| | per-build written | alias written |
|---|---|---|
| 13.0.4 amd64 | 2026-07-21 09:56:03Z | **2026-07-22 05:36:05Z** |
| 13.0.4 arm64 | 2026-07-21 09:56:14Z | **2026-07-22 05:36:34Z** |
| 13.1.1 amd64 | 2026-07-21 08:53:04Z | **2026-07-22 05:42:05Z** |
| 13.1.1 arm64 | 2026-07-21 08:53:16Z | **2026-07-22 05:42:36Z** |

All four alias objects landed within six minutes of each other, ~20 hours after
their per-build counterparts. That is a batch job re-publishing a coordinated
release, not an incident.

We were caught across the rewrite:

| UTC | Evidence | Result |
|---|---|---|
| 07-21 20:57 | run `29867929092`, SLSA provenance | alias fetched, `cd8c8b31…` / `bcf8b9fb…`, **OK** |
| 07-22 05:36 | GCS object generation | alias **overwritten** |
| 07-26 19:01 | run `30215944820` | alias amd64, `did NOT match` `cd8c8b31…` |
| 07-26 20:49 | run `30219798190` | alias amd64, `did NOT match` `cd8c8b31…` |

The 13.0.4 release we published was built from bytes that no longer exist at
the URL it fetched them from. Nothing changed on our side — the artifact moved
under a correct pin.

**The two paths permanently serve different bytes.** Confirmed on all four
objects, three verified passes each, every one internally consistent with its
own sidecar:

| | alias | per-build | delta |
|---|---|---|---|
| 13.0.4 amd64 | `54eceec7…` 337 697 955 B | `cd8c8b31…` 337 694 041 B | +3 914 |
| 13.0.4 arm64 | `591ac184…` 321 125 583 B | `bcf8b9fb…` 321 121 554 B | +4 029 |
| 13.1.1 amd64 | `0c071169…` 363 257 098 B | `e4744321…` 363 255 678 B | +1 420 |
| 13.1.1 arm64 | `8403dc0b…` 345 122 382 B | `28ef74a3…` 345 128 051 B | −5 669 |

A ~0.001% delta that changes sign between arches is repackaging — tar metadata,
gzip framing — not different content.

**There is no stale sidecar.** The 13.0.4 amd64 alias object was written at
05:36:05Z and its `.sha256` at 05:36:08Z — three seconds apart. They have never
disagreed. The 07-26 workstation read that returned the pre-rewrite value came
from a stale cache, not from upstream publishing a contradiction.

**Every earlier conclusion in this log about this finding was wrong and is
retracted:**

- *"Our pin was bad."* No. It verified on both arches on 2026-07-21.
- *"Our arm64 pin never matched upstream."* No. Provenance records the alias
  arm64 content hashing to exactly `bcf8b9fb…`, the value we had pinned.
- *"We pinned the per-build artifact while downloading the alias."* No. The
  pins came from the alias sidecar (`79a2bde`) and CI verified them against
  alias content.
- *"The alias serves content its own sidecar disowns."* No. Written three
  seconds apart, consistent ever since.

**The flapping** — 13.1.1 alias pinned `0c07116…`, passing 21:06Z, failing
21:55Z, passing 22:16Z — is not upstream instability. That object has been
stable since 07-22 05:42. The likeliest cause is a CDN edge still serving the
pre-rewrite generation, which would also explain the stale sidecar read on the
same day. Untested: `curl --resolve` against individual edge IPs would settle
it.

**Fix: pin and download the per-build artifact.** The build id is not derivable
from the version, but it is recoverable — it appears in the GitHub release asset
names (`grafana_<ver>_<id>_linux_amd64.deb`), and GitHub is already this
definition's Renovate datasource. So the version stays the single knob Renovate
turns, `refresh-grafana.sh` resolves the id and rebuilds the url, and the
artifact we verify is the artifact we fetch. A re-cut release lands at a new
build-id URL rather than overwriting ours.

**Still worth reporting upstream**, but far narrower than the first draft: a
published release artifact was overwritten ~20 hours after publication,
breaking a consumer that pinned the digest served at release time. Not "your
checksum is broken" — everything upstream publishes is internally consistent.
Draft in
[`upstream/2026-07-26-grafana-oss-release-alias-overwritten.md`](upstream/2026-07-26-grafana-oss-release-alias-overwritten.md).

**Method note.** Six diagnoses: "bad pin" → "upstream replaced the artifact" →
"two paths, two artifacts" → "replaced, sidecar left stale" → and finally
"rewritten on a schedule, sidecar always fine, and the two paths really are two
artifacts." Diagnoses 2 and 3 were each partly right and each retracted in
error. The cost was a wrong rationale committed to the definition, a stale
comment left in `refresh-grafana.sh`, and two upstream drafts built on
mechanisms we could not support.

Three habits caused it, in increasing order of embarrassment:

1. **Measuring by hand.** Every number in the early diagnoses came from
   `curl -sSL <url> | sha256sum` — no `--fail`, no `-o`, no length check, on a
   ~322 MiB object. That command hashes a truncated body without complaint. It
   happened not to be wrong here, which is luck, not method.
2. **Ignoring our own build record.** Every build logs its `sha256sum -c` line;
   every release build records the source URL and digest in SLSA provenance.
   Both sat in GitHub Actions the whole time and nobody read them until the
   fourth pass.
3. **Never asking the object what it was.** This was settled by two HTTP
   headers — `last-modified` and `x-goog-generation` — on objects we had been
   arguing about for a week. Four `curl -I` calls at any point would have ended
   it.

**Ask the artifact, then ask your own pipeline, then measure by hand.** We did
it in exactly the wrong order. `scripts/verify-arch-pins.sh` closes the related
gap: every pinned arch is now fetched and checked in CI, not just the one the
PR gate happens to build. The host-side checks that produced the tables above
are kept in [`upstream/checks/`](upstream/checks/) so any of this can be
re-measured.

### Post-bump rescan — what 13.1.1 actually changed

The empirical answer to "does bumping fix it", from the gate's scan of the
rebuilt image. 16 findings (1 CRITICAL, 15 HIGH), and the shape matters more
than the count:

| Binary | Findings |
|---|---|
| `bin/grafana` (main) | kin-openapi **CRITICAL**, tempo ×2, grpc |
| `plugins-bundled/elasticsearch/…` | grpc, stdlib ×3 |
| `plugins-bundled/zipkin/…` | x/net ×4, grpc, stdlib ×3 |

**The bump worked for the main binary.** The three stdlib findings
(#22/#24/#26) are gone from `bin/grafana` — 13.1.1 was built with a patched Go
toolchain, exactly the lever we predicted. Prometheus (#25) disappeared
entirely; 13.1.1 carries a fixed version.

**The residue is in bundled plugin binaries.** Grafana ships prebuilt datasource
plugins, and those were *not* rebuilt with the new toolchain — they still report
`stdlib v1.26.3` and older grpc (v1.80.0, v1.79.3 — older than the main
binary's v1.81.1). Two consequences:

- The stdlib findings are no longer a whole-image property. They are confined to
  plugins that only execute when the matching datasource is configured, which is
  a materially different exposure from "on the path of every TLS handshake".
  That is a **reachability** distinction, and the right way to settle it is
  govulncheck per binary, not an assertion.
- **New findings appeared that no issue tracks**: `golang.org/x/net` ×4 in the
  zipkin plugin (CVE-2026-25681, -27136, -33814, -39821). Bumping a repackage
  image does not monotonically reduce findings — it swaps one dependency graph
  for another. The daily rescan will file these; they are recorded here first so
  the swap is not mistaken for a regression in the gate.

**#25 (prometheus) — outcome corrected: fixed by the bump, not `not_affected`.**
The statement in `vex/CVE-2026-42151.openvex.json` is retained because its
reasoning is version-independent and would hold again if the module returned,
but it is currently **inert**: the finding it excuses no longer exists. Logging
this because "the VEX worked" and "the finding went away" look identical from a
count, and only one of them is true here.

**Where these numbers come from, and what the second tool says.** The table
above is Trivy's, taken from the gate's job summary. Grype ran on the same image
as the CRITICAL second opinion (Req 6.6) and reports **six** HIGH/CRITICAL where
Trivy reports sixteen. The gap is stdlib ×6 and x/net ×4, which grype either
does not flag or rates lower: it sees a single x/net advisory
(`GHSA-5cv4-jp36-h3mw`) and calls it Medium, not four HIGH. That is not a
contradiction, since the two databases split advisories differently, but the
per-binary attribution above has exactly one source and should be read that way.

Grype did corroborate the central claim without being asked for it. Its output
lists `google.golang.org/grpc` at **three different versions in one image**:
v1.79.3, v1.80.0 and v1.81.1. A single Go binary links one version of a module,
so three versions means three binaries, compiled at different times. That is the
bundled-plugin thesis falling out of an independent tool that was only present
to double-check a CRITICAL.

**"New in 13.1.1" rests on absence of evidence.** There is no CI scan of grafana
at 13.0.4 to diff against: the scan gate landed 2026-07-22, after that image was
built, and every grafana PR build since has either failed before the scan or run
on 13.1.1. What stands in for a diff is the daily rescan, which still scans the
*published* 13.0.4 image and has filed no x/net issue across 07-27, 07-28 and
07-29 (7 distinct HIGH/CRITICAL over all images). Three passes with current
advisory data would have filed them if they were present. Good evidence, but not
a before/after diff, and the table above should not be read as one. Merging the
bump closes the gap for free: the rescan will then hold scans of both tags.

---

### Evidence gap, stated plainly — CLOSED 2026-07-30, see below

The two `not_affected` statements rest on **architectural** analysis — what the
shipped entrypoint is, and what the advisory's affected component is — not on
symbol-level proof. That reasoning is sound and checkable, and it is written
into each statement's `impact_statement` so a reader can disagree with it. But
it is weaker than a measurement.

Closing that gap needs `govulncheck -mode=binary` in CI, which is not yet wired.
Two constraints shaped this: the devcontainer cannot reach `vuln.go.dev` or pull
the private image (so it cannot be done locally), and our own binaries build with
`-w -s`, which may degrade govulncheck to module-level precision on them.
Grafana's binary is upstream's build and may fare differently.

**Follow-up:** add a govulncheck reachability job to the PR scan path, and
revisit #30 and both `not_affected` statements with it. Until then this
paragraph is the honest caveat on the two statements above.

*The follow-up landed. It cost one of the two statements.*

---

## 2026-07-30 — the gate could not suppress, and what that hid

Two findings, and the second one only exists because of the first.

### The scan gate has never applied a VEX statement, and could not have

`triage/vex/` has been wired into the PR gate since 2026-07-22. It has
suppressed nothing in that entire time, on any run. The gate's own
"⚠️ statements exist but suppressed nothing here" warning fired correctly every
time and pointed at the product identifier — which the same summary printed as
`<unavailable>`, for the same underlying reason nobody connected.

**Cause.** Trivy builds the `pkg:oci/...` product purl a statement has to match
out of the image's **RepoDigest**. `docker/build-push-action` with
`load: true, push: false` produces an image that has none — never pushed, never
pulled — so Trivy's root component came out with a random UUID `bom-ref` and no
`purl` field at all. There was nothing for a product identifier to match.

This is not a defect in our statements' shape. With no root purl, **no** product
identifier matches in any form:

| Product `@id` | digest present | digest absent |
|---|---|---|
| `pkg:oci/grafana@sha256:…?arch&repository_url` | suppressed | 0 |
| `pkg:oci/grafana?repository_url=…` (ours) | suppressed | 0 |
| `pkg:oci/grafana` bare | suppressed | 0 |
| `ghcr.io/mm-weber/dhc/grafana:13-alpine3.23` | — | 0 |

Reproduced locally with `trivy image --input <docker-save tarball>`, which has
the same empty-`RepoDigests` shape, and confirmed against a digest-bearing copy
of the same image where every form suppresses. Upstream has this as
[trivy#9399](https://github.com/aquasecurity/trivy/issues/9399) — "null PURL for
local images breaks VEX matching" — agreed but unshipped as of 0.72.0, measured
rather than assumed.

**The asymmetry worth noticing:** the `accepted-risk` lane was never affected.
`--ignorefile` matches on *package* purls, not the OCI root, so it works with or
without a digest — verified. The weaker lane worked the whole time; the stronger
one silently did not.

**Fix.** A push is the only thing that mints a RepoDigest, so the PR path pushes
to a throwaway local registry and scans that. Because the registry host is no
longer ghcr.io, the gate scans copies with the purl qualifiers stripped;
published statements stay precisely scoped and are what `cosign attest` attaches.
That blinds the gate to exactly one field, which was measured, not assumed —
with qualifiers stripped it still catches a wrong image name, a near-miss name,
a wrong purl type and a wrong subcomponent. `scripts/lint-vex-product.sh`
(Req 6.17–6.19) covers the registry host by exact string comparison, which is a
stronger check than "did a finding disappear".

**Method note, and it is the same one as last time.** Both symptoms — the inert
statements and the `<unavailable>` identifier — were printed by our own job
summary for over a week. The summary was written to `$GITHUB_STEP_SUMMARY` only,
which needs a scope this repo's PAT does not have, so nobody could read it from
where the work happens. *Ask your own pipeline first* was the lesson recorded on
2026-07-26. It was recorded and then not applied.

### RETRACTED — CVE-2026-28377, `github.com/grafana/tempo` (#27)

The statement written on 2026-07-26 is **withdrawn**, and
`vex/CVE-2026-28377.openvex.json` is deleted.

It claimed `vulnerable_code_not_in_execute_path`. The govulncheck job that
landed the same day measures the opposite, on the shipped binary:

```
symbol | GO-2026-5359 | CVE-2026-28377, GHSA-ffqx-q65f-36jf
       | github.com/grafana/tempo v1.5.1-0.20260427112133-525d1bab07e0
       | github.com/grafana/tempo/pkg/tempopb/resource/v1 | MarshalTo
```

**Req 6.14 forbids that combination** — a reachable symbol may not be excused as
not-in-execute-path — and 6.14 was written the same week, by us, for exactly
this case.

There is an argument for the statement, and it is not good enough. `MarshalTo`
is protobuf codegen, reached because Grafana speaks tempopb as a **client**;
the advisory is about a Tempo *server's* `status/config` handler disclosing an
S3 key. So a symbol from the affected module is called, but plausibly not the
disclosing path. That is exactly the shape of reasoning the measurement exists
to discipline: upstream lists the symbol as affected, we do not get to
re-scope their advisory from the outside, and "plausibly not" is not evidence.

**Outcome: no treatment. The gate stays red on #27**, alongside #23. It is
triaged with the rest of the open findings rather than excused on its own.

Note what nearly happened. The statement was wrong from the day it was written,
and the broken gate hid that — a suppression that suppresses nothing is
indistinguishable from one that is right. Fixing the plumbing is what made it
falsifiable, and the first thing it did was falsify it.

### Still open

18 uncovered on grafana (1 CRITICAL, 17 HIGH), across three binaries:

| Binary | Findings |
|---|---|
| `bin/grafana` | kin-openapi **CRITICAL**, tempo (#23), x/text (#39), grpc (#28) |
| `data/plugins-bundled/elasticsearch/…` | stdlib ×3, x/text, grpc |
| `data/plugins-bundled/zipkin/…` | x/net ×4, stdlib ×3, x/text, grpc |

**govulncheck cannot answer #30.** Zero mentions of kin-openapi across all 37 of
its findings, and it does report module-level results when it cannot resolve
symbols — so the advisory is simply not in the Go vulnerability database. It is
GHSA-only. The tool built to settle our one CRITICAL cannot see it, and that
needs saying plainly rather than being read as a clean result.

govulncheck also found **8 findings Trivy missed** (x/net CVE-2026-46600,
-42506, -42502, -25680; otel; klauspost/compress; aws-sdk-go). Three scanners,
three different answers, and the union is larger than any one of them.

## 2026-08-03 — a fix that arrived on its own, and the lint rule it broke

### FIXED — CVE-2026-42151, `github.com/prometheus/prometheus` (#25)

The statement written on 2026-07-26 argued `vulnerable_code_not_in_execute_path`.
It is now **superseded** rather than withdrawn: the finding is gone, because the
13.0.4 → 13.1.1 bump carried a fixed Prometheus.

Four points, two of them independent of any scanner:

| | |
|---|---|
| Issue #25 | `prometheus/prometheus` **v0.305.3**, fixed in **0.311.3** |
| grafana **13.0.4** `go.mod` | `replace prometheus/prometheus => v0.305.3` — where the vulnerable version came from |
| grafana **13.1.1** `go.mod` | requires **v0.312.0**, replace directive gone |
| our 13.1.1 scan | reports CVE-2026-42151 nowhere — not uncovered, not suppressed |

The middle two are upstream source. They say the same thing the scanner says,
without depending on it.

**Outcome: `fixed`, scoped to `13.1.1-alpine3.23`.** The 2026-07-26
`not_affected` statement is **kept verbatim**, timestamp untouched, and the
`fixed` statement is appended with a later one; the document goes to `version: 2`
with `last_updated` set (Req 6.22). OpenVEX consumers take the latest statement
per (vulnerability, product), so nothing is lost and nothing is stale.

Deleting it would have left only the outcome. The argument we made in July — and
whether it was any good — is the part worth being able to re-read.

→ `vex/CVE-2026-42151.openvex.json`

### The lint forbade the only honest way to say it

Writing that statement failed `scripts/lint-vex-product.sh`, which rejected a
version on **every** product purl and reported it as Req 6.17 — a rule the spec
never actually stated.

The rule was half right, and had looked entirely right because until now every
statement in this repo had the same status:

- **`not_affected`** claims the vulnerable code cannot execute *in this image*.
  That holds across rebuilds, so the product must stay versionless. A pinned
  digest would suppress until the next build and then silently stop matching —
  the failure mode this whole lane exists to prevent.
- **`fixed`** claims that *particular versions* carry the remedy. Stated
  versionless it excuses the CVE on every image ever published under that name,
  including `13.0.4-alpine3.23`, which is still in the registry and still
  vulnerable. That is not a scoping detail; it is a false claim.

Now Req 6.20/6.21 split on the status, and the linter reads it. A `fixed` product
names the published **tag**, not a digest: every build of 13.1.1 carries the fix,
so a digest would be wrong by being narrower than the claim. `vexctl`'s own
examples do the same — versioned product for `fixed`, bare for `not_affected`.

Two gaps left open on purpose, so they are not mistaken for covered: nothing
checks that `status` is one of OpenVEX's four labels, so a `"Fixed"` typo lints
clean and suppresses nothing with any consumer; and nothing checks that a
superseding statement's timestamp is actually later than the one it supersedes.
The tests guard 6.22's shape, not its semantics.

### Measured, not predicted: 19 uncovered

The 2026-07-30 entry above projected 18 (1 CRITICAL, 17 HIGH). The run on
`ccae635` measured **1 CRITICAL + 18 HIGH**: retracting #27 returned tempo
`CVE-2026-28377` to `bin/grafana`, which now carries five findings, not four.

| Binary | Findings |
|---|---|
| `bin/grafana` | kin-openapi **CRITICAL** (#30), tempo ×2 (#23, #27), x/text (#39), grpc (#28) |
| `data/plugins-bundled/elasticsearch/…` | stdlib ×3, x/text, grpc |
| `data/plugins-bundled/zipkin/…` | x/net ×4, stdlib ×3, x/text, grpc |

**All 18 HIGH are `symbol`-level reachable**, so Req 6.14 forecloses
`not_affected` on every one of them. The remaining exits are fix, transfer,
accept and avoid. `fix` is spent at the image level — 13.1.1 is the newest
grafana release, nothing since 2026-07-21.

None of these are treated yet. They are triaged one at a time, from
`bin/grafana` down.

## 2026-08-04 — first treatment: CVE-2026-27145 (#22)

### TRANSFER — stdlib CVE-2026-27145, two bundled plugin binaries (#22)

`crypto/x509` quadratic complexity parsing DNS names in a certificate
(GO-2026-5037, CWE-407, HIGH). Fixed in Go 1.25.11 and 1.26.4. EPSS 0.0094 as of
2026-07-23, not on the CISA KEV catalogue. Neither number changes the treatment;
they order the queue.

**Where it is, after the bump.** The 2026-07-26 entry above classified this as
FIX and bumped 13.0.4 → 13.1.1. That worked for `bin/grafana`, which upstream
rebuilt on go1.26.5 and which no longer carries the finding. It did not work for
the two bundled plugin binaries, which upstream ships prebuilt into the release
tarball and which are still go1.26.3:

| Binary | Toolchain | Reachability |
|---|---|---|
| `usr/share/grafana/bin/grafana` | go1.26.5 | finding gone |
| `…/plugins-bundled/elasticsearch/gpx_…` | go1.26.3 | `symbol` |
| `…/plugins-bundled/zipkin/gpx_…` | go1.26.3 | `symbol` |

`symbol` level forecloses `not_affected` under Req 6.14, and correctly so: the
vulnerable function is not merely linked, govulncheck resolved a call path to
it.

**Why the four treatments land where they do.**

*Mitigate* is measured closed, not assumed closed. 13.1.1 is the newest Grafana
release. The newest plugin releases are elasticsearch v12.8.0 and zipkin
v12.4.5, and `go version -m` on the release assets themselves puts both on
go1.26.3, the same toolchain as the bundled copies. There is no version of
anything we could bump to that clears this today.

*Not affected* is foreclosed by the reachability above.

*Avoid* is genuinely available and is being declined, which is worth stating
plainly rather than dressing up as unavailability. The image definition could
exclude both `plugins-bundled/` directories. That would drop the Elasticsearch
and Zipkin datasources from the image, so it would no longer be a drop-in
Grafana, and the catalogue's premise is that these images substitute for the
upstream ones. Declining avoidance is a product judgement, not a technical
constraint, and it is the reason an acceptance is needed at all.

*Transfer* is where it lands. The fix belongs in the plugin repositories: they
resolve their own toolchain through `plugin-ci-workflows` rule 2, from the
`go.mod` in the plugin directory. Grafana's own `go.mod` is already `go 1.26.5`,
and `scripts/catalog-plugins-defaults` in `grafana/grafana` lists both plugins
unpinned, so nothing in the core repository can move them.

**Outcome: TRANSFER, per binary, expiring 2026-11-02.** Two entries rather than
one, because two upstreams on two release schedules own the two halves and
deciding one must not silently decide the other (Req 6.23). The elasticsearch
half waits on
[grafana/grafana-elasticsearch-datasource#410](https://github.com/grafana/grafana-elasticsearch-datasource/issues/410).
The zipkin half waits on
[grafana/grafana-zipkin-datasource#94](https://github.com/grafana/grafana-zipkin-datasource/issues/94),
whose ask is the narrower of the two: the go1.26.4 bump already landed there in
PR #79 on 2026-06-22 and simply has not been released.

Transfer is not absolution. We are still shipping the finding, so it is an
acceptance with an external owner: it lives in `accepted-risk/`, is never
attested (Req 6.8), and expires. The realistic clearing event is a Grafana
release that rebundles plugins built on go1.26.4 or newer, which is expected
inside the window; the daily rescan reports the entry from 14 days out either
way.

### Scope, not status — the July CVE-2026-42151 statement keeps its claim (#25)

Compiling per build made scope mean something, and the first thing it showed was
that our own oldest statement had none. Compiled for a hypothetical grafana
14.0.0, the `not_affected` written on 2026-07-26 about 13.0.4 still applied:

```
as-is    1 statement compiled   <- the July not_affected, on a release nobody examined
scoped   0 statements compiled  <- finding surfaces, forces a fresh call
```

Req 6.31 makes versionless an argument rather than a default. Which scope is
right turns on the kind of claim, not on the status: "this image never starts a
Prometheus server" is as true of 14.0 as of 13.0.4, while "this build does not
reach the symbol" rests on what the release links.

This one is the first kind, and its own `impact_statement` already said so. So
it stays versionless and its `status_notes` now records why, with the token the
lint checks for. **Nothing about the claim, its justification, its impact
statement or its timestamp changed** — Req 6.22 keeps the argument on the
record, and this adds the scope that was previously implicit rather than
restating what was argued.

The alternative was to scope it to `13.0.4-alpine3.23` and leave the text
untouched, which is more faithful to the letter of 6.22. It was not taken
because it narrows a structural claim to one release and would have to be
re-argued on every bump, which is the churn 6.31 exists to avoid. Recorded here
because editing a retained statement at all is a thing that should be visible.

A note on review finding 2.4's own example. It says suppressing on the
still-pullable 13.0.4 is wrong because that image "genuinely carries
prometheus/prometheus v0.305.3". Carrying a vulnerable version is not being
affected — separating the two is what VEX is for — and this statement was
argued about 13.0.4 and claims unreachability there. The defect is forward
coverage only, which 2.4's next paragraph states correctly.

## 2026-08-05 — CVE-2026-21728 is fixed in what we ship (#23)

### FIXED — `github.com/grafana/tempo`, scoped to 13.1.1-alpine3.23 (#23)

Tempo DoS via unbounded search result limits (GHSA-p4r4-xvrq-gvmc, CWE-400,
`AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:N/A:H`, EPSS 0.0065, not KEV). One binary,
`usr/share/grafana/bin/grafana`.

**The scanner is comparing versions, not code.** `github.com/grafana/tempo` has
no `/v2` module path while its releases are v2.x and v3.x, so those tags are not
consumable through that path and Grafana tracks `main` by commit on the v1 line:

| | |
|---|---|
| grafana 13.1.1 `go.mod` | `github.com/grafana/tempo v1.5.1-0.20260427112133-525d1bab07e0` |
| advisory affected range | `>= 1.3.0, < 2.8.4` (plus the 2.9 and 2.10 branch ranges) |
| fix | `650eb1985a07`, PR #6525, 2026-02-20 |

Every `v1.5.1-0.<anything>` sorts below `2.8.4` by semver, permanently, however
recent the commit. So this reports on a build that carries the remedy, and will
keep reporting on every future one.

**The fix is in the tree we ship**, by ancestry rather than by version string.
GitHub's compare of the fix commit against grafana's pin: `ahead_by 337,
behind_by 0`. The pinned commit contains it.

**Why `symbol`-level reachability does not contradict that.** The fix changed a
*default value*, it did not remove a function, so the symbol is still linked and
still called. govulncheck draws its ranges from the same advisory data and
inherits the same mismatch. Req 6.14 forecloses `vulnerable_code_not_in_execute_path`
for a reachable symbol — this is a different claim with different evidence, and
6.14 does not reach it.

**Outcome: `fixed`, scoped to `13.1.1-alpine3.23`.** Not versionless, and the
scoping is the load-bearing part: the published `13.0.4-alpine3.23` pins
`cbe5f845dc7b`, which the same comparison puts `behind_by 483`. **That image is
genuinely affected**, and a versionless claim would have excused it.
→ `vex/CVE-2026-21728.openvex.json`

Verified in both directions before committing: compiled for a 13.1.1 build the
statement applies and its product becomes that build's digest; compiled for the
published 13.0.4 it is dropped, naming the tag and the build it did not match.

This is also the first statement that could not have worked before today. Until
Req 6.28-6.30 it would have carried a tag straight to Trivy and suppressed
nothing, silently — which is exactly how the CVE-2026-42151 `fixed` statement
sat inert for two days without anyone noticing.

**Not treated here: #27**, `CVE-2026-28377`, same module and the same artifact.
Its fix `bb8ca663` (2026-03-17) is also an ancestor of the same pin,
`behind_by 0`, so it resolves the same way. It needs its own statement rather
than a superseding one, because the 2026-07-26 document was *deleted* during
that retraction rather than retained — Req 6.22 postdates it.

### FIXED — CVE-2026-28377, `github.com/grafana/tempo`, scoped to 13.1.1-alpine3.23 (#27)

Information disclosure of an S3 SSE-C encryption key through Tempo's
`status/config` handler (GHSA-ffqx-q65f-36jf, CWE-326,
`AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:N/A:N`, EPSS 0.0015, not KEV).

Mechanically this is #23 again — same module, same artifact. Advisory range
`< 2.10.3` sorts every v1-line pseudo-version below the fix by semver,
permanently, so the scanner reports on a build carrying the remedy:

| Comparison | Result |
|---|---|
| fix `bb8ca663` (PR #6711, 2026-03-17) → 13.1.1 pin `525d1bab07e0` | `ahead_by 218, behind_by 0` — fix present |
| fix `bb8ca663` → published 13.0.4 pin `cbe5f845dc7b` | `behind_by 602` — genuinely affected |

**Outcome: `fixed`, scoped to `13.1.1-alpine3.23`.**
→ `vex/CVE-2026-28377.openvex.json`

### This does not reopen the 2026-07-30 retraction

#27 is the finding whose `not_affected` was withdrawn, and the withdrawal was
firm: *"upstream lists the symbol as affected, we do not get to re-scope their
advisory from the outside, and 'plausibly not' is not evidence."* That stands.
The two claims are not the same claim:

| | Retracted 2026-07-30 | Written today |
|---|---|---|
| Says | the vulnerable code is here but cannot execute | the vulnerable code is not here |
| Rests on | an argument about which routes Grafana registers | commit ancestry against the pinned tree |
| Justification | `vulnerable_code_not_in_execute_path` | status `fixed`, no justification field |
| Measured? | no, and govulncheck contradicted it | yes, `behind_by 0` |

Req 6.14 is untouched: it forecloses `vulnerable_code_not_in_execute_path` for a
reachable symbol, and this is not that justification. The symbol is still linked
and still called — `bb8ca663` changed how a config value is *handled*, it did not
remove a function — which is precisely why a reachability tool cannot settle
this and ancestry can.

Hindsight makes the retraction look better, not worse. The July statement was
written while **13.0.4** was the shipped image, and 13.0.4 is `behind_by 602`.
It was wrong twice: wrong justification, and wrong about the very image it was
written for. Today's claim is true only of 13.1.1, which is why it carries that
tag rather than being stated for every release.

**Supersession does not apply here.** The 2026-07-26 document was *deleted*
during the retraction rather than retained, so there is no earlier statement to
carry a later timestamp against; Req 6.22 postdates that decision. This is a
fresh document, and the record of what was argued lives in this log rather than
in the artifact. Nothing was published and then withdrawn either: 13.0.4's
attestations were created 2026-07-21, five days before that statement was
written, and grafana has not been released since.

Verified both directions before committing. Compiled for a 13.1.1 build, all
four statements in the lane apply. Compiled for the published 13.0.4, both
tempo claims are dropped by name and only the structural `not_affected` for
CVE-2026-42151 survives — which is correct, since 13.0.4 genuinely carries both
tempo findings.

## 2026-08-05 — the other two stdlib findings (#24, #26)

Both sit in the same two bundled plugin binaries as #22, both at `symbol` level,
so Req 6.14 forecloses `not_affected` on each. Measured on the real release
assets rather than read off the earlier table:

| Binary | #22 CVE-2026-27145 | #24 CVE-2026-42504 | #26 CVE-2026-39822 |
|---|---|---|---|
| `plugins-bundled/elasticsearch/…` | ✓ | ✓ | ✓ |
| `plugins-bundled/zipkin/…` | ✓ | ✓ | ✓ |
| `bin/grafana` | — | — | — |

`bin/grafana` carries none of them: upstream rebuilt it on go1.26.5. Every one
of these is a property of the go1.26.3 toolchain the two plugin binaries were
built with, which is why one tracker per plugin covers all of them.

### TRANSFER — stdlib CVE-2026-42504, two bundled plugin binaries (#24)

`mime` DoS decoding a crafted header full of invalid encoded-words
(GHSA-h524-452v-82p9, CWE-407, `AV:N/AC:L/PR:N/UI:N/S:U/C:N/I:N/A:H`, EPSS
0.0056, not KEV). Fixed in go1.25.11 and 1.26.4 — the same fix line as #22.

**Outcome: TRANSFER, per binary, expiring 2026-11-02.** Identical to #22 in
every respect, including the trackers: both upstream issues were written about
the *toolchain* rather than about one advisory, so neither needs amending.

### TRANSFER — stdlib CVE-2026-39822, needs a toolchain nobody has landed (#26)

`os.Root` improperly follows symlinks out of the root on Unix
(GHSA-xcgv-8mv7-v8c7, CWE-61, `AV:L/AC:L/PR:L/UI:N/S:U/C:H/I:H/A:H`, EPSS
0.0018, not KEV). Local vector, unlike the other two, and the only one of the
three whose exit is different.

**Fixed in go1.25.12 / 1.26.5 / 1.27.0-rc.2 — one step past the others.**
Checked against both upstreams' current `go.mod` rather than assumed:

| Repo | `go.mod` on `main` | Clears #22 / #24 | Clears #26 |
|---|---|---|---|
| grafana-zipkin-datasource | `go 1.26.4` | yes, on any release | **no** |
| grafana-elasticsearch-datasource | `go 1.26.3` | no, needs a bump first | **no** |

So a zipkin release cut from `main` today — exactly what issue #94 asks for —
would clear #22 and #24 and leave this one standing. No upstream has landed a
toolchain that fixes it.

**Outcome: TRANSFER, per binary, expiring 2026-10-04 — 60 days, not the 90 the
others carry.** The ceiling is for an acceptance that at least has a route out;
this one's exit is not yet visible in anyone's tree, which is closer to
indefinite and earns an earlier re-decision rather than a later one. The daily
rescan reports it from 14 days out, so the notice lands around 2026-09-20.

Worth saying plainly: a release from `main` will make #22 and #24 disappear and
this entry will still be there. That is the expiry doing its job rather than a
failure — but if the zipkin release lands and nobody re-reads this, it will look
like an entry that stopped mattering. It has not.

Verified before committing: 12 findings on the two-binary tree drop to 6, each
of the six exceptions suppressing in its own binary and none silent.

## 2026-08-07 — 13.1.2, and the index that had it all along

### The bump that could not be resolved, and why that was our defect

`refresh-grafana.sh` recovered the per-build id from GitHub release assets, and
v13.1.2 published with **zero**. So did v13.0.5, v13.1.3, and v13.0.3 / v12.4.5 /
v12.3.8 back in June. Adding `apt.grafana.com` as a second index fixed six of
those — it carries a build id for v13.0.3, and
`…/grafana/release/13.0.3/grafana_13.0.3_28022233908_linux_amd64.tar.gz` is
served, so the old resolver could never have bumped to a release that was
complete the whole time.

It did **not** fix 13.1.2, and the conclusion drawn from that — "upstream has
not published it, the release is not consumable" — was wrong. The artifact was
there:

```
grafana_13.1.2_30900078095_linux_amd64.tar.gz  → 200  2215a38a59b5…
grafana_13.1.2_30900078095_linux_arm64.tar.gz → 200  660cc31dbd15…
```

Grafana's own download page (`grafana.com/grafana/download/13.1.2`) carries that
build id. Three indexes were consulted — apt, rpm, GitHub releases — and none of
them was the one that had it. **An artifact absent from every index we happen to
read is not an artifact that does not exist**, and the distinction decides what
you do next: the first reading says "wait for upstream", the second says "widen
the search". Three days were lost to the first.

How long the download page has carried the id is not established here; it was
found because it was checked, which is the only claim this entry makes about it.

The pins were verified independently by `verify-arch-pins.sh` against upstream
before anything was committed, and both sidecars match what the alias serves —
so PR #36 had the right bytes all along, pinned to the path that gets rewritten.

### Re-scoped, not restated — the three version-scoped statements

13.1.2 does not publish `13.1.1-alpine3.23`, so `lint-vex-product.sh` failed the
three statements pinned to it (Req 6.20). Checked before moving them rather than
assumed: **both dependency pins the arguments rest on are byte-identical in
13.1.2** — `github.com/grafana/tempo v1.5.1-0.20260427112133-525d1bab07e0` and
`github.com/prometheus/prometheus v0.312.0`. The commit-ancestry evidence for
#23 and #27, and the replace-directive evidence for #25, carry over untouched.

| Statement | Scope | Change |
|---|---|---|
| CVE-2026-21728 (#23) | `13.1.2-alpine3.23` | product + the two sentences naming 13.1.1 |
| CVE-2026-28377 (#27) | `13.1.2-alpine3.23` | product + the two sentences naming 13.1.1 |
| CVE-2026-42151 (#25) `fixed` | `13.1.2-alpine3.23` | product + `status_notes` |
| CVE-2026-42151 (#25) `not_affected` | versionless | **untouched** |

The versionless one stays versionless: it is the structural claim, and Req 6.31
is about the kind of argument rather than the release. Timestamps are unchanged
throughout — they record when the argument was made, and Trivy orders
supersession by them.

Recorded because editing a retained statement is a thing that should be visible
(same reason as the 2026-08-04 entry above).

### What 13.1.2 is expected to settle

It bumps every module under the three findings still uncovered on `bin/grafana`,
onto exactly the first-patched version in each advisory:

| Module | 13.1.1 | 13.1.2 | First patched | Finding |
|---|---|---|---|---|
| `getkin/kin-openapi` | 0.140.0 | 0.144.0 | 0.144.0 | **#30 CRITICAL** |
| `google.golang.org/grpc` | 1.81.1 | 1.82.1 | 1.82.1 | #28 |
| `golang.org/x/text` | 0.37.0 | 0.40.0 | unconfirmed | #39 |

That is a prediction, not a measurement — the scan gate on this PR is what
settles it, and #30 is the one worth watching, since govulncheck cannot see the
advisory at all and Trivy is the only instrument that reports it. The bundled
plugin binaries are a separate question: their x/net, x/text and grpc findings
belong to two other upstreams, and whether a 13.1.2 tarball bundles newer plugin
builds is unmeasured.

### Measured on the real 13.1.2 tarball — 11 uncovered drop to 6

The prediction above is now a measurement. Trivy 0.72.0 over the extracted
release tarball, all three Go binaries:

| Binary | 13.1.1 | 13.1.2 |
|---|---|---|
| `bin/grafana` | kin-openapi **CRITICAL**, tempo ×2, x/text, grpc | tempo ×2 |
| `plugins-bundled/elasticsearch/…` | stdlib ×3, x/text, grpc | stdlib ×3 |
| `plugins-bundled/zipkin/…` | x/net ×4, stdlib ×3, x/text, grpc | x/net ×4, stdlib ×3, x/text, grpc |

**14 HIGH, 0 CRITICAL.** #30 is gone — kin-openapi appears nowhere, and the
catalogue's only CRITICAL closed by *fix* rather than by exception. #28 and #39
cleared from `bin/grafana` as predicted, and unpredicted, from the elasticsearch
plugin too: 13.1.2 rebuilt that binary with current dependencies. It did not
rebuild zipkin's, which is now the only stale binary in the image.

The six existing exceptions still matched after the version change — checked
rather than assumed, since a bump is exactly when a `paths:` glob or a purl
could quietly stop matching and Req 6.26 would report a dead entry.

### TRANSFER — the zipkin plugin's own dependencies, six findings (#28, #39)

Everything still uncovered is in one binary and belongs to one upstream, and it
is no longer about the toolchain: these are the plugin's own module versions.
Upstream's `main` already fixes all six, and has gone unreleased since
2026-05-18:

| Module | in the shipped binary | zipkin `main` | Clears |
|---|---|---|---|
| `golang.org/x/net` | v0.49.0 | **v0.56.0** | -25681, -27136, -33814, -39821 |
| `golang.org/x/text` | v0.33.0 | **v0.39.0** | CVE-2026-56852 (#39) |
| `google.golang.org/grpc` | v1.79.3 | **v1.82.1** | GHSA-hrxh-6v49-42gf (#28) |

So it is the same ask as the three stdlib entries already waiting: issue #94,
a release cut from `main`. One release clears these six *and* two of those
three. **Outcome: TRANSFER, six entries, expiring 2026-11-02** — aligned with
the existing zipkin entries rather than dated from today, so one upstream has
one re-decision date instead of two.

**Reachability is not claimed for any of the six, and that is deliberate.**
govulncheck could not be installed — `golang.org` and `proxy.golang.org` are
both unreachable from the devcontainer — so unlike the stdlib entries above,
no symbol-level measurement backs these. A transfer is the honest treatment for
an unmeasured finding: it asserts the finding is real and that someone else owns
the fix, which is the conservative reading. `not_affected` is what would require
the measurement, and it is not being claimed. The PR's own govulncheck step
(Req 6.13) produces this data in CI, where it can be read.

Worth saying plainly about the four x/net findings: **no issue tracks them.**
They were first seen in the 2026-07-30 scan and noted then as untracked; they
have been untriaged rather than merely untreated ever since. These entries are
the first decision anyone has recorded about them.

Verified before committing: 12 of 12 exceptions suppress, none silent, and the
only findings left standing are the two tempo ones the VEX statements cover.

## 2026-08-13 — the fifth x/net finding, and a bump that cannot fix it (#56)

### TRANSFER — CVE-2026-46600, the fifth finding in the zipkin plugin (#56)

`golang.org/x/net/dns/dnsmessage`: denial of service parsing an invalid DNS
record. HIGH, EPSS 0.0034 (26.7 pct), not in CISA KEV. Filed by the daily rescan
as #56, which is the first this lane has heard of it from Trivy — though it is
not new to us. The 2026-08-02 govulncheck run listed it among the eight findings
Trivy missed. Three months later Trivy has it too, which is the same
three-scanners-three-answers point recorded above, arriving in the other
direction.

**Measured, not inferred from the CVE list.** Scanned the published image
(`grafana:13-alpine3.23`, `sha256:6e391848…`) with the pinned trivy 0.73.0:

```
CVE-2026-46600  golang.org/x/net v0.49.0 -> fixed 0.56.0  HIGH
  usr/share/grafana/data/plugins-bundled/zipkin/gpx_grafana-zipkin-datasource_linux_amd64
```

One binary, and it is the binary four x/net findings already wait in. Same
module, same shipped version, same fix version. So this is the fifth of a set,
not a new problem: `main` carries x/net v0.56.0 and clears all five together.

**The interesting part is what it is not.** A fix exists upstream, which by
Req 6.5 would ordinarily point at a version bump rather than a transfer — and
there is an open bump PR (#36, grafana 13.1.3) sitting right there. It cannot
help. The plugin is bundled into the grafana tarball we repackage, so the only
path to a fixed binary is a plugin release, and there has not been one:

| | |
|---|---|
| newest zipkin release | **v12.4.5, 2026-05-18** — still, checked today |
| fix location | `main` only (x/net v0.56.0) |
| `main` moving? | yes — commits through 2026-08-10 |
| upstream ask | issue #94, open, last touched 2026-08-04 |

No grafana version can bundle what upstream has never released. 13.1.3 will not
clear this finding and neither will 13.1.4; the release is the gate, not the
grafana version. Recording that explicitly because "there is a fixed version"
reads like remediation is available, and here it is available to upstream only.

**Outcome: TRANSFER, one entry, expiring 2026-11-02** — the date its four
siblings already carry, not 90 days from today. One upstream, one re-decision.

Reachability is not claimed, for the same reason as the other five: no
symbol-level measurement backs it, and a transfer asserts the finding is real
and someone else owns the fix, which is the conservative reading of an
unmeasured finding. `not_affected` is what would need the measurement (Req 6.14,
6.15) and it is not being claimed — though it is worth noting a DNS message
parser is not obviously on a datasource plugin's path, which is exactly the kind
of guess Req 6.15 exists to stop anyone banking.

Verified before committing, against the real published image with the gate's own
inputs — compiled VEX plus the ignorefile: **1 uncovered before, 0 after**, and
the new entry suppresses the finding it names rather than matching nothing.

## 2026-08-13 — 13.1.3, a bump that changes no finding (#36)

### Re-scoped, not restated — the three version-scoped statements, again

13.1.3 does not publish `13.1.2-alpine3.23`, so `lint-vex-product.sh` failed the
three statements pinned to it (Req 6.20) — the same failure the 13.1.2 bump
produced on 2026-08-07, arriving the same way. Checked before moving them rather
than assumed: **both dependency pins the arguments rest on are byte-identical in
13.1.3**, read out of the shipped binary rather than out of a go.mod:

```
github.com/grafana/tempo        v1.5.1-0.20260427112133-525d1bab07e0
github.com/prometheus/prometheus v0.312.0
```

So the commit-ancestry evidence for #23 and #27 and the replace-directive
evidence for #25 carry over untouched, exactly as at 13.1.2.

| Statement | Scope | Change |
|---|---|---|
| CVE-2026-21728 (#23) | `13.1.3-alpine3.23` | product + the two sentences naming a version |
| CVE-2026-28377 (#27) | `13.1.3-alpine3.23` | product + the two sentences naming a version |
| CVE-2026-42151 (#25) `fixed` | `13.1.3-alpine3.23` | product + `status_notes` |
| CVE-2026-42151 (#25) `not_affected` | versionless | **untouched** |

The versionless one stays versionless for the reason recorded on 2026-08-04: it
is the structural claim, and Req 6.31 scopes by the kind of argument rather than
by the release. Timestamps unchanged throughout.

Worth stating because it was briefly proposed the other way: the `fixed`
statement is **not** a candidate for deletion just because Trivy no longer
reports the finding. It is the supersession Req 6.22 wants kept on the record,
and Req 6.21 forbids a `fixed` statement without a version — so re-scoping is
the only move that keeps both rules satisfied. "Suppresses nothing today" is not
the same property as "says nothing".

### Measured on the real 13.1.3 tarball — the finding set does not move

Downloaded the pinned artifact (sha256 `e0fd22aa…`, matching the definition),
extracted it, and ran trivy 0.73.0 over all three Go binaries:

| Binary | 13.1.2 | 13.1.3 |
|---|---|---|
| `bin/grafana` | tempo ×2 | tempo ×2 |
| `plugins-bundled/elasticsearch/…` | stdlib ×3 | stdlib ×3 |
| `plugins-bundled/zipkin/…` | x/net ×4, stdlib ×3, x/text, grpc | x/net ×**5**, stdlib ×3, x/text, grpc |

**15 HIGH, 0 CRITICAL**, against 14 at 13.1.2. The one added is CVE-2026-46600,
and it is not the bump's doing: x/net v0.49.0 was in that binary all along and
the advisory reached Trivy's database this week (#56, transferred today). Set
aside that arrival, and **13.1.3 changes nothing about this image's
vulnerability surface** — same modules, same versions, same findings, in the
same three binaries.

That is worth recording rather than glossing. A patch bump that clears nothing
is still worth landing — it is the release we would have to be on before any
future fix could reach us, and staying behind accrues nothing — but it should
not be described as a security improvement, and the zipkin binary remains the
one stale thing in the image, exactly as it was at 13.1.2.

Every accepted-risk entry still matched after the version change — checked
rather than assumed, since a bump is exactly when a `paths:` glob or a purl can
quietly stop matching and Req 6.26 would report a dead entry. Reproduced the
image layout (`usr/share/grafana/…`) over the extracted tarball so the globs
resolve: **15 findings without the ignorefile, 2 with it** — 13 suppressed by 13
entries, none silent. The two left standing are the tempo pair the re-scoped
statements cover; VEX cannot apply in a rootfs scan, which has no OCI root
component purl to match.

Verified the scope actually moved rather than the prose alone: compiled against
this build's tags gives 4 statements and 0 drops, and compiled against the old
13.1.2 tags drops all three re-scoped products and keeps only the versionless
claim.

---

## 2026-09-02 — FIX by fetch-phase module bump — CVE-2026-56854, `golang.org/x/crypto` v0.53.0 (#112, cert-manager half)

*Images: cert-manager-controller, cert-manager-webhook, cert-manager-cainjector.
Grafana's half of #112 is a repackaged upstream binary, cannot be patched, and
stays under_investigation in the nightly attestations; the issue remains open
for it.*

GO-2026-6303: `x/crypto/ssh` below 0.55.0 does not enforce the source-address
critical option for non-public-key auth callbacks. Upstream v1.21.1 pins
v0.53.0; the newest release, checked against the releases API, carries no fix.
The version-bump path is closed, exactly the GHSA-hrxh-6v49-42gf shape from
2026-07-26.

**The mechanism that entry asked for is now established.** The July attempt
patched via a `runs:` step and the sandbox refused it (no egress, by design).
The frontend's fetch phase is where dependency surgery belongs, and the action
is `go/bump@v2` — primary-verified this time, not secondary: Docker's own
catalog uses it 936 times, including etcd bumping `golang.org/x/crypto` and
`google.golang.org/grpc@v1.82.1` (the very version #28 wanted) with `deps:`,
`download: true`, `tidy: true`, per cmd-submodule `work-dir`. Bumped in each
`cmd/*` submodule because the binary resolves through *its* `go.mod`
(`replace … => ../../`), and minimal version selection makes the pin a floor:
a later upstream requirement wins, an accidental downgrade cannot happen.

**Decision: fix.** Chosen over a `not_affected` statement deliberately, to
exercise the remediation lane end to end (owner call, 2026-09-02). The
inapplicability evidence exists and is recorded as defence in depth, not as
the justification: the advisory's entry points (`ssh.NewServerConn`,
`connection.serverAuthenticate`) are absent from all three binaries' function
tables, measured 2026-09-01 with a positive control that finds those symbols
in a deliberately vulnerable build. None of the three serves SSH.

**Machine-readable form:** a `fixed` statement
(`triage/vex/CVE-2026-56854.openvex.json`) scoped to `1.21.1-alpine3.23`,
subcomponent `pkg:golang/golang.org/x/crypto`, per the CVE-2026-21728
precedent. Digests published before the bump genuinely carry v0.53.0 and are
outside its scope. Timing: the statement and the bump merge together, and the
merge itself publishes fixed digests through the release arm within minutes,
so the window in which the tag-scoped claim could meet an unfixed digest in a
rescan compile is practically zero; a failed merge build would announce
itself red.

**Also in this change:** the Go toolchain image moves 1.26.5 → 1.27.0 (the
#113 busybox fix, applied to these three definitions at last), which is what
lets them build at all; and the bump pin is tracked by a new Renovate manager
(marker comment above the `deps:` line, `go` datasource), because a security
pin must not go invisible (Req 7.6).

**Second finding, same pass — CVE-2026-84304, `google.golang.org/grpc`
v1.82.1 (controller and webhook; cainjector carries no grpc).** Surfaced by
this very PR's gate once the x/crypto CRITICAL and the eight go1.26.5 stdlib
HIGHs (cleared by the 1.27.0 toolchain) stopped drowning it, and named by the
gate's new failure annotation on its first day in service. Fixed in 1.83.1;
upstream pins 1.82.1 and no release carries it, so the same `go/bump` step
gains `google.golang.org/grpc@v1.83.1` in the two definitions that have the
module, with its own Renovate marker and a `fixed` statement
(`triage/vex/CVE-2026-84304.openvex.json`) scoped to the two products. This
is the direct descendant of the 2026-07-26 grpc entry: upstream's own move
to 1.82.1 retired that finding, a new advisory arrived on the version they
moved to, and the between-releases lane now exists to answer it same-day.

**Exit condition:** drop the `go/bump` step from all three definitions when
an upstream release pins `golang.org/x/crypto` at v0.55.0 or newer AND
`google.golang.org/grpc` at v1.83.1 or newer; the Renovate release PR for
those versions is the reminder, this entry is the record.

---

## 2026-09-02 — first full-enumeration rescan: the legacy tags scanned in place (task 9.5, Req 2.22)

Run 33624552846 (11:25 UTC, the first `rescan.yml` after task 9.3 merged) was
the first time the catalogue looked at everything it has ever published:
`enumerate-catalogue.sh` walked all 6 repositories into 50 platform-manifest
rows across 37 tags (16 supported, 21 superseded), the visibility invariant
(task 9.4) passed on every repository and tag, and every manifest was scanned
by its own digest — no `--platform`, nothing to downgrade. One issue came out
of it, #121, CVE-2026-84304 in grpc on the supported cert-manager-controller,
cert-manager-webhook and grafana digests; the cert-manager half was fixed the
same afternoon (the entry above, PR #122), grafana's stays open there.

**The ten legacy tags** (cert-manager-controller, -webhook and -cainjector
`1.20`, `1.20.3`, `1.21.0`; grafana `13.0`, `13.0.4`; valkey `9.0`, `9.0.5`)
kept their digests, as decided on 2026-08-22: cosign signed their indexes
only, so a re-point would have served an unsigned manifest. Their arm64
halves, never read by a scanner since they were published, were scanned for
the first time. Findings per tag and platform, reproduced locally the same
day with the same scanner, database and compiled VEX as the run (the run's
own reports are in its `rescan-33624552846` artifact):

| Tags (one digest) | Platform | Uncovered | Notable |
|---|---|---|---|
| cert-manager-controller `1.20`, `1.20.3` | amd64 / arm64 | 1 CRIT / 12 HIGH each | x/crypto CRITICAL; nine go1.26.x stdlib HIGHs; grpc GHSA-hrxh-6v49-42gf (the #28 grpc, upstream's later move retired it for 1.21.x) |
| cert-manager-controller `1.21.0` | amd64 / arm64 | 1 CRIT / 10 HIGH each | same set minus the two stdlib findings 1.21.0's toolchain already carried fixes for |
| cert-manager-webhook `1.20`, `1.20.3` / `1.21.0` | amd64 / arm64 | as controller | identical package graph for these findings |
| cert-manager-cainjector `1.20`, `1.20.3` / `1.21.0` | amd64 / arm64 | 1 CRIT / 11 HIGH, 1 CRIT / 9 HIGH | no grpc in its module, so no GHSA-hrxh |
| grafana `13.0`, `13.0.4` | amd64 / arm64 | 3 CRIT / 26 HIGH each | CVE-2026-21728 and -28377 reported: their `fixed` statements are scoped to 13.1.3 and correctly did NOT apply here (Req 6.30 doing its job; 13.0.4 is genuinely affected, as the statement's own impact text says); CVE-2026-76905, -77354 and GHSA-r277-6w6q-xmqw appear only on 13.0.x, fixed upstream by 13.1 |
| grafana `13.1.2` | amd64 | 2 CRIT / 26 HIGH | the current-line backlog, minus the 13.0-only trio |
| valkey `9.0`, `9.0.5` / `9.1.1`, `9.1.1-compat` | amd64 / arm64 | 0 CRIT / 2 HIGH each | CVE-2026-14456 only (#107) |

**What the arm64 halves showed:** on every legacy index the arm64 manifest
carries exactly the findings its amd64 sibling carries — same package set,
built from the same pins in the same run — so the fear the 2026-08-04
withdrawal encoded ("published, signed, never read") resolves to "nothing
architecture-specific was hiding". That could only be known by scanning;
now it is measured, and it will be re-measured every day.

**On issues.** Task 9.5 was written as "whatever those carry becomes
under_investigation and issues". The Terms adopted since (primitives pass,
2026-08-26) place a superseded digest outside the scope of issues and
clocks: its content never changes and its findings accrue by design, so an
issue per finding would be a daily restatement of "the past is old". The
enumeration honours the Terms: superseded manifests are scanned daily and
their reports kept in the run artifact under `trivy-superseded/`, issues
derive from supported digests only, and this entry is the one place the
first sweep's findings are written down. That is the standing
interpretation of 9.5, not a gap.

## 2026-09-03: 13.1.5, the grafana backlog session (grafana half of #112, #121)

*Image: grafana. Decisions taken one at a time in a per-group session
(owner calls, 2026-09-02 and 2026-09-03). Every number below was measured on
the published 13.1.5 release asset (`grafana_13.1.5_33098073184_linux_amd64.deb`,
sha256 `15c8ace2…a62e`), extracted and read with `go version -m` and scanned
with the same Trivy and the same ignorefile the gate uses; the CI gate on the
bump PR (#132) reported the identical thirteen findings.*

### FIX by upstream bump: x/crypto and the server's stdlib wave

13.1.5 (released 2026-09-02 08:12 UTC) rebuilt `bin/grafana` with **go1.26.6**
and **x/crypto v0.55.0**. That retires, on the server binary, the eight go1.26.4
stdlib findings and CVE-2026-56854 (GO-2026-6303). The `not_affected` statement
drafted for the grafana half of #112 on 2026-09-02 was therefore never
published: the finding it excused stopped existing before the statement
landed, and a statement that suppresses nothing says nothing (2026-07-26,
same reasoning). The bump is Renovate's own commit, carried on this branch
because the bump cannot merge alone (below).

### Re-scoped, not restated: the three version-scoped statements, a third time

Both pins the arguments rest on are byte-identical in 13.1.5, read out of the
shipped binary:

```
github.com/grafana/tempo         v1.5.1-0.20260427112133-525d1bab07e0
github.com/prometheus/prometheus v0.312.0
```

So CVE-2026-21728 (#23), CVE-2026-28377 (#27) and the `fixed` half of
CVE-2026-42151 (#25) move to `13.1.5-alpine3.23`: product plus the sentences
naming a version, timestamps unchanged, exactly as on 2026-08-13. The
versionless `not_affected` half of #25 stays untouched.

### TRANSFER: the zipkin plugin again, nine findings, one stale bundle

13.1.5 bundles zipkin **v12.4.6** (built 2026-08-13, go1.26.4, grpc v1.82.1).
On this build Trivy reports eight stdlib findings (CVE-2026-33818, -39821,
-46600, -56853, -56858, -56859, -56860, -56862; fixed go1.26.6) and
CVE-2026-84304 (grpc, fixed 1.83.1), plus CVE-2026-39822, which the existing
entry still covers. Two of the eight (39821, 46600) had entries already, keyed
to `x/net` because that is where 13.1.3's zipkin build carried them; the new
build fixed x/net and reintroduced the same CVEs through the toolchain, so the
purl moved and the entries went inert. Fail-closed, as designed: an entry that
matches nothing suppresses nothing.

The plugin's own **v12.4.7** (2026-08-27) is built with go1.26.7 and links
grpc v1.83.1, which clears all nine. The fix exists and is released; Grafana
bundled the older one. **Decision: transfer**, extending the existing #94
transfer to the nine, all on the 2026-11-02 re-decision date (the 39822 entry
joins it: its earlier 60-day window was for an exit nobody had landed, and
the exit has landed). Reachability is not claimed: the binary is stripped,
govulncheck stops at module level, Req 6.16 calls that unmeasured.

### TRANSFER: the server binary's own pins, thrift and grpc (grafana/grafana#131921)

`bin/grafana` 13.1.5 links `github.com/apache/thrift`
v0.23.1-0.20260429145742-d2acd3c49e58 (CVE-2026-43871, GHSA-8wv5-x4w7-5gww,
infinite loop in the Go binding, fixed 0.24.0) and `google.golang.org/grpc`
v1.82.1 (CVE-2026-84304, GHSA-vp52-pcj8-j9qc, heap exhaustion via HTTP/2 DATA
frame fragmentation, fixed 1.83.1).

- **Fix lane: closed.** A repackaged tarball has no fetch-phase bump (the lane
  that answered the same grpc advisory on cert-manager the day before), and
  Renovate is on the newest release. grafana `main` already pins thrift 0.24.0
  and grpc 1.83.0, so upstream is one bump and one backport away.
- **Applicability lane: closed by the rules.** Neither advisory has a
  golang/vulndb report (checked through GO-2026-6355), so govulncheck cannot
  see them; Req 6.15 requires a symbol- or package-level citation for
  `vulnerable_code_not_in_execute_path`, and Req 6.16 treats the absence as
  unmeasured. The thrift pin also predates every change to `lib/go` between it
  and the 0.24.0 tag, so the commit-ancestry route that works for tempo is
  closed too. Context recorded, not claimed: the default `[grpc_server]`
  binds `127.0.0.1:10000`, and the thrift readers are linked through the
  legacy `jaeger-client-go` tracing client, off unless configured.
- **Avoid: not available.** Both sit inside the server binary.

**Decision: transfer**, one upstream issue for both,
[grafana/grafana#131921](https://github.com/grafana/grafana/issues/131921),
drafted in `upstream/2026-09-03-grafana-server-thrift-and-grpc-below-fixed.md`
and filed unmodified. Expiry 2026-11-02, inside the 90-day HIGH ceiling and on
the zipkin re-decision date, so one review covers the whole image.

### Retired: ten entries that now match nothing

The elasticsearch plugin in 13.1.5 is built with go1.26.7, so its three
transfer entries (CVE-2026-27145, -42504, -39822) cover nothing. The zipkin
build fixed x/net (v0.56.0) and x/text and moved grpc to 1.82.1, so its
entries for CVE-2026-25681, -27136, -33814, -56852, GHSA-hrxh-6v49-42gf and
the x/net-keyed 39821 and 46600 cover nothing either, and 27145 and 42504 are
gone with go1.26.4. Deleted rather than kept: an ignorefile entry that matches
nothing is silent in Trivy, and a silent entry is a future false sense of
coverage. The elasticsearch issue (#410) can close on this evidence.

Measured after the rewrite: the extracted 13.1.5 filesystem, scanned with the
new ignorefile, leaves exactly the two tempo findings, which the re-scoped
`fixed` statements cover on the published image.

### The mechanism: why 13.1.5 arrived a day late

Renovate had computed the 13.1.5 update since the morning of 2026-09-02 and
opened nothing. Two configuration defects, both found by running the pinned
Renovate at debug level against the repository, fixed in #131: the repository
sat at exactly Renovate's default cap of ten open branches, so the patch
branch was skipped silently every run ("Reached branch limit"); and the
grafana post-upgrade task was keyed on the `github-releases` datasource, which
the pinned tools share, so a kyverno rebase ran `refresh-grafana.sh` against
`scripts/`, failed, and the failed-artifact status write (refused, the token
lacks `statuses: write`) aborted the run before the dashboard rewrite. #130
(separate patch and minor PRs for grafana) had been necessary but was not
sufficient. Owner-side follow-up: `statuses: write` on the Renovate token.

## 2026-09-04: the first no-change day, and what it measured (task 10.3, ADR 0004)

Two rescans ran on the same commit. The manual one (run 33854524508, 08:39
UTC) failed at the re-attest step on one write of about ninety: `cosign
attest --type vuln --replace` on valkey's compat 9.1.2 platform manifest,
where Rekor answered "already exists" to an upload cosign's client had
retried, then 404 for that entry by UUID from a lagging replica. The registry
showed the write never landed, nothing else was writing, and the scheduled
run three hours later (33867898868, 11:25 UTC) wrote all 35 manifests. A
Sigstore race, met with a bounded retry (#145): three attempts, each failure
named, three failures still a failure.

The scheduled run is the measurement ADR 0004 waited for:

| Measured | Result |
|---|---|
| platform manifests scanned by digest | 35 of 35, no failures, no new issue |
| digests re-attested / unchanged | 3 / 16 |
| previous documents per digest, OpenVEX count before | 1 and 1 on all 19 |
| Rekor entry of the replaced layer retrievable after the replace | yes, 3 of 3 |
| OpenVEX attestations per target, counted from the registry | exactly 1 on all 54 |

The three re-attested digests are all grafana. 13.1.5 had been rebuilt that
morning, and the release job compiles without the open-issue map, so its
first rescan adds the issue links: a one-time change, by design. 13.1.2 and
13.1.3 had no input change at all. Their documents carry, for one finding
and one package, an `affected` statement (excepted in the zipkin binary) and
an `under_investigation` statement (uncovered in the server binary); the
compiler paired last time's statements by finding and package only, so the
second always looked changed and was re-stamped on every compile. Measured
by recompiling 13.1.2 against its own attested document: ten statements
re-stamped before the fix, none after (#144). A replace that changes nothing
is a Rekor entry for nothing.

The daily rebuild of the same morning (run 33856617294) published new digests
for six of seven components and failed cert-manager-cainjector in the base
package install, a definition identical to its two siblings that built in
the same minute; tonight's run retries. The Renovate tool-bump PRs failing
`validate` are by design: the checksum half of a pin is manual.

## 2026-09-06: the valkey compat variant, recorded as a transfer (task 11.4, Req 4.5)

The decision that `chart/valkey/` deploys the `-compat` image (busybox beside
the server, a shell for the chart's init script) was made on 2026-08-25 and
lived in the chart README's prose. It is now structured metadata in
`chart/valkey/chart.yaml` (`compat:`), validated by `chart/chart.schema.yaml`
and clocked by `scripts/lint-compat.sh`: decided 2026-08-25, review by
2026-11-24, after which validate fails until a dated re-decision lands
(Req 4.8), and the rescan reports the lapse daily (Req 4.9).

It is a transfer. The ask is drafted in
`triage/upstream/2026-08-25-valkey-helm-init-container-image.md`: an
`initContainer.image` value defaulting to the main image, the shape the chart's
exporter already has. Measured again on 2026-09-06 with
`triage/upstream/checks/valkey-helm-init-container.sh`: on chart 0.11.0 and
0.12.0 alike, in the standalone Deployment and the replica StatefulSet, the
init container renders whenever the workload does (no block of its own, only
the mode switch that renders the workload), from the main image helper,
running a `/bin/sh` script that calls tee, cat, rm, mkdir and date; no value
replaces or disables it. Owner item: file it against
valkey-io/valkey-helm and record the number in `compat.issue` and here. When
upstream ships the value, the runtime image can carry this chart and the
variant retires.

Same day, mechanism: Renovate now tracks the three upstream chart versions
(a helm-datasource manager over `chart/<name>/chart.yaml`, never automerged,
Req 3.11) and automerges digest-only bumps of the catalogue's own image pins
under `chart/` behind the required checks (Req 3.12). The valkey index
already lists 0.12.0, so the manager's first run offers a real chart bump
through the e2e upgrade path.

## 2026-09-07: the valkey-helm ask is filed (#247)

The transfer recorded on 2026-09-06 now has its tracker: the owner filed
[valkey-io/valkey-helm#247](https://github.com/valkey-io/valkey-helm/issues/247), open, body the draft from `## Summary`
down. `chart/valkey/chart.yaml` (`compat.issue`) points at it, and the draft
and the `triage/upstream/README.md` table say filed.

Before filing, the draft was cut to the problem and the ask (#157) and put
through two reviews, one for prior art and one briefed to argue against
filing. The ask held (right repo, active, no existing knob, no design reason
for the init container to share the main image: it appeared on the chart's
second day as a refactor of an inline `sh -c` wrapper, and the one stated
reason for a separate container, secret isolation in upstream PR #14, is
kept by a different image). Two claims were corrected: the exporter's value
is `metrics.exporter.image`, and the init script also calls chmod, touch,
sha256sum and cut on the ACL path, so the 2026-09-06 entry's list of five
utilities was incomplete; `compat.reason` now says "standard utilities".
`initResources`, an init-container-only value present since 0.11.0, went
into the ask as precedent.

Next check: an answer on #247, or the `review_by` date 2026-11-24, whichever
comes first.

## 2026-09-08: a week of nightly publishes that changed nothing (task 9.2, Req 2.15)

Found while explaining a digest-only chart-pin PR (#163): the grafana digest
published by the 09:08 rebuild and the one it replaced project to the same
654 package entries under the comparator's own projection, and the last four
nightly runs had published all seven definitions each. Cause: build.yml
installed cosign in the release part, after the publish-on-change comparator,
and the runner image ships no cosign, so `cosign download attestation` failed
with "command not found", which the comparator read as an unreadable
attestation, which by design publishes. Every night from 2026-09-02 (the
first scheduled run after task 9.2) published every definition: 28 needless
digests through 2026-09-08, each scanned, signed, attested and tagged in
order, each then rescanned daily as a superseded digest, each opening a
digest-only chart-pin PR. The 09-04 entry above recorded "published new
digests for six of seven" without asking why.

Fix: cosign installs before the comparator, and the comparator refuses (exit
2, the run fails naming the tool) when docker, cosign or jq is missing,
instead of returning a verdict; the suite gained the case. The 28 digests
stay, superseded, under the no-deletion rule; nothing about them is wrong
except that they were unnecessary. First proof: the next nightly should
discard all seven and log the reproducibility measurement instead.

## 2026-09-10: grafana 13.2.1 declined; the definition rides the stable maintenance track (PR #89)

Renovate's minor PR (#89) had been red for a week on two gates: three
hand-written statements pinned to the 13.1.5 tag, and the scan gate naming
162 uncovered pairs on the 13.2.1 image, against 14 findings on 13.1.5. The
gate's message is cut at 4,000 characters, so the two releases were fetched
as GitHub release packages, their `usr/share/grafana` trees (the same tree
the image ships) scanned with the gate's scanner and aperture, and every Go
binary read with `go version -m`.

What 13.2 changed: eleven core datasources (Prometheus, Loki, Tempo, Jaeger,
InfluxDB, MySQL, MSSQL, PostgreSQL, OpenTSDB, Pyroscope, Cloud Monitoring)
left the server for bundled plugin binaries. 13.1.5 ships 3 Go binaries
(server, elasticsearch, zipkin); 13.2.1 ships 14. Each plugin is built on
its own, with toolchains from go1.25.7 (OpenTSDB, with x/net 0.51.0) to
go1.26.7 and library pins behind the server's: 32 CVEs over 174 binary and
finding pairs, one CRITICAL (CVE-2026-56854, golang.org/x/crypto below
0.55.0, in the Loki, MSSQL and Cloud Monitoring plugins). The server binary
itself improved (thrift and the two grpc findings, all known; the tempo pair
left it). The tempo pair moved into the tempo plugin, which pins a tempo
commit from 2025-05-29, before the 2026-02-20 fix commit the 13.1.5 `fixed`
statement rests on (that server pins a commit from 2026-04-27): on 13.2.1
those two are real, not a scanner artefact. Zipkin is the same stale 12.4.6
build in both, so its eleven transfers carry unchanged.

Grafana keeps two tracks: the newest minor with features, the previous minor
with fixes, and both ship patches on the same days (13.1.3, 13.1.4 and
13.1.5 beside 13.2.0 and 13.2.1). The decision: this definition rides the
stable maintenance track. 13.2.1 is declined, not deferred: a minor is not an
update to apply but a decision to take when its stream becomes the stable
one, that is, when 13.3 ships. Avoidance was not available (dropping the
bundled binaries removes the core datasources), and taking 13.2.1 would have
meant about thirty transfers with a 30-day clock on the CRITICAL for a
release whose server is no safer than the one published.

Mechanism, so the decision does not depend on remembering it: Renovate keeps
patches on the adopted line flowing as their own PRs, opens one PR per minor
stream (so 13.2.x stays offered after 13.3 exists), and holds every grafana
minor behind Dependency Dashboard approval (register row M24). #89 is closed
with this entry as its reason. Open on the stable line: CVE-2026-84445 in
grpc 1.83.1 (issue #186), the next decision.

## 2026-09-17: six supply-chain issues from a rate-limited read (task 11.6, Req 3.13)

Found while checking the state of the repository on 2026-09-16: the daily
rescan (run 35091969642) had failed its authenticity step and filed six
`supply-chain` issues, #212 to #217, one for every git-sourced definition
(cert-manager's three, hardened-app, valkey and valkey-compat), each saying
GitHub's verification statement "could not be read". Cause: the step handed
the workflow token to the shell as `GH_TOKEN`, the name gh reads, while
`github_verification` in `scripts/definition-lib.sh` read `GITHUB_TOKEN`, so
every statement was requested anonymously, on the sixty-an-hour budget of a
hosted runner's shared address. On the previous six days that budget held;
on 2026-09-16 it was gone (the governance step, later in the same job,
recorded "HTTP Error 403: rate limit exceeded" from its own reads, which are
anonymous by design and were reported unreadable rather than filed). The
check read "could not ask" as "the answer was bad". Re-run locally the same
day with a token, all seven signals verify: the pinned content moved nowhere
and no key changed.

Fix: the helper reads `GH_TOKEN` too, and the check gains a third outcome
beside verified and mismatch. An origin it cannot read (the tag listing,
GitHub's statement, grafana's version statement, a checksum sidecar) is
recorded as not measured, named with the origin and the HTTP status or
transport error, and fails the run without filing an issue; a mismatch is
reserved for an origin that answered (Req 3.13). The six issues are closed
with a comment pointing here once the fix is on main: the mismatch they
claim was never measured. First proof: the next scheduled rescan should
report seven verified and none not measured, and file nothing.

Retries, added the same day: a read that fails is tried again three times,
resting 10, 30 and 90 seconds (a Retry-After header sets the rest, capped
at two minutes), so a blip costs seconds, not a red day. A primary rate
limit is the one thing not retried: its budget resets on the hour, so three
tries over two minutes would only have added two minutes per definition to
the 09-16 run; the message names the reset time instead.

## 2026-09-18: the fetch-phase bumps retired with cert-manager 1.21.2 (#208; CVE-2026-56854, CVE-2026-84304)

The 2026-09-02 entry set the exit condition for the `go/bump@v2` step in the
three cert-manager definitions: drop it when an upstream release pins
`golang.org/x/crypto` at v0.55.0 or newer and `google.golang.org/grpc` at
v1.83.1 or newer, the release PR being the reminder. v1.21.2 (released
2026-09-11, Renovate's #208) is that release: its go.mod moves x/crypto
v0.53.0 to v0.56.0 and grpc v1.82.1 to v1.83.2, and the release notes name
both as security bumps (#9265; #9255, #9317). Both halves of the condition
hold, so the step goes from all three definitions in the same PR, and #204's
bump of the pin to v0.57.0 earlier today is moot the moment it lands.

The two `fixed` statements move with the release, as the grafana 13.1.x
statements did: product version `1.21.2-alpine3.23`, the notes and impact
statements now saying fixed upstream rather than fixed by the catalogue's
bump, document version 2, the first-seen timestamps kept. The 1.21.1 digests
keep the OpenVEX attested to them, so the record of how those builds were
fixed travels with the artifacts it describes. The Renovate manager test that
asserted the markers in the live definitions now proves the capture on a
fixture in the definition's shape and holds the live definitions pin-free.

One more thing the retirement takes with it: on #208's first build the
controller job failed inside the `go/bump` action's own package step
(`grep sed yq`), a failure mode that belonged to the step, not to the
definition. The proof is the PR's scan gate: three 1.21.2 builds, the
statements applied to the tag they name, nothing uncovered.

## 2026-09-18: not affected: CVE-2026-84445, no binary in the grafana image builds an xDS server (#186, #225)

Grafana 13.1.6 (Renovate's #225, released 2026-09-15) was the fix-forward
hoped for in #186, and it does half of it: the server binary moves
`google.golang.org/grpc` from v1.82.1 to v1.83.2 and the bundled
elasticsearch datasource's v1.83.1 copy is gone too. One copy remains, the
bundled zipkin datasource at v1.82.1: the same stale v12.4.6 build that
already carries nine transfers to grafana-zipkin-datasource#94, and whose
upstream fixed this very thing on 2026-09-10 (v12.4.8 links grpc v1.83.2)
without a grafana release bundling it yet. So the finding is not closed by
the bump, and the PR's scan gate said so: CVE-2026-84445 uncovered, beside
the two tempo statements it dropped for being scoped to 13.1.5.

**What the vulnerability is.** GHSA-2v4p-qf9q-27wj: a server built with
`xds.NewGRPCServer()` installs an xDS routing interceptor on every RPC; on a
request carrying neither `:authority` nor `Host`, that interceptor indexes
an empty authority list and the process panics. The vulnerable code is the
interceptor, and only an xDS server installs it.

**Decision: not affected, vulnerable code not in the execute path,
version-independent.** No binary in this image builds an xDS server, and
that is a property of what the image runs, not of which grpc it vendors.
Measured on the published 13.1.5 binaries (index digest 9228cff90ec4,
linux/amd64), pulled from ghcr.io and read in place:

| binary | grpc | method | `grpc/internal/transport` (control) | `grpc/xds*` | `NewGRPCServer` | xDS server package |
|---|---|---|---|---|---|---|
| `bin/grafana` | v1.82.1 | `go tool nm`, 497,941 symbols | 459 | 77: `xds/googledirectpath` 36, `xds/bootstrap` 23, `xds/csds` 9, `xds` 9 | 0 | 0 |
| `plugins-bundled/zipkin/gpx_…_linux_amd64` | v1.82.1 | package paths (`strings`; the binary is stripped) | 444 | 0 | 0 | 0 |
| `plugins-bundled/elasticsearch/gpx_…_linux_amd64` | v1.83.1 | package paths (stripped) | 447 | 0 | 0 | 0 |

The server's `grpc/xds` linkage is the client-side google-c2p resolver the
Google Cloud SDKs bring in (`cloud.google.com/go/storage` and `monitoring`
in 13.1.6's go.mod); it references the plain `grpc.NewServer` once and
`NewGRPCServer` never. The plugins serve the host through the plugin SDK's
plain gRPC server and link no `grpc/xds` package. GitHub code search finds
no import of `google.golang.org/grpc/xds` and no `xds.NewGRPCServer` in
grafana/grafana, the zipkin and elasticsearch datasource repositories or
grafana-plugin-sdk-go. The zipkin binary downloaded from its own v12.4.6
release (sha1 as published) is byte-identical to the bundled one, so the
measurement does not depend on this image's packaging. No positive control
for an xDS server was buildable here (the devcontainer cannot reach the Go
proxy); the control is the same method finding the sibling packages in every
binary, and the symbol table of the server naming the one plain server
constructor it does use.

**Machine-readable form:** `triage/vex/CVE-2026-84445.openvex.json`, a
versionless `not_affected` statement with the `version-independent:` note
(the README's structural case), subcomponent `pkg:golang/google.golang.org/grpc`,
so it covers every copy in every build, the superseded 13.1.5 digests
included, each of which was measured. The two tempo `fixed` statements move
to `13.1.6-alpine3.23`: the pin is byte-identical to 13.1.5's
(`v1.5.1-0.20260427112133-525d1bab07e0`), so the commit-ancestry argument of
2026-08-05 carries unchanged. The CVE-2026-42151 `fixed` statement moves too: 13.1.6
requires prometheus/prometheus v0.312.0 with no replace directive, as 13.1.1
through 13.1.5 did, past the 0.311.3 fix; its note now says so. The 2026-09-03 transfer of CVE-2026-84304 on
the server binary becomes moot with 13.1.6 (grpc v1.83.2) and is left to
expire with its siblings; the zipkin transfers stand until a grafana release
bundles v12.4.8 or newer. #186 closes on evidence once the rescan reads the
statement from the attested 13.1.6 digest; #203 unblocks with it.

## 2026-09-20: the repository's own dependencies join the loop: Dependabot alerts as a Renovate input (CVE-2026-35469, CVE-2026-29181)

GitHub had two high alerts open on `test/go.mod`, the e2e harness:
`github.com/moby/spdystream` v0.5.0 (CVE-2026-35469, an unvalidated frame
parser, fixed 0.5.1) and `go.opentelemetry.io/otel` v1.36.0 (CVE-2026-29181,
baggage-header amplification, fixed 1.41.0), both indirect, through
client-go's SPDY transport and the framework's featuregate package. Nothing
read them: Renovate's dashboard had warned "Cannot access vulnerability
alerts" since July, and a token that can read them still leaves indirect Go
modules disabled in the gomod manager. Reconstructed here from the manifests
against GitHub's advisory database because the maintainer's own PAT cannot
read alerts either; the count matched GitHub's.

Exposure: none to anything published. Both live only in the harness, which
never calls exec or port-forward (the SPDY parser never runs) and never
serves HTTP (the baggage propagator never runs), measured over `test/`. A
hygiene gap, not a security one, but a channel nobody reads is how the next
real one hides.

Decision, the owner's on 2026-09-19 and 2026-09-20: the channel becomes an
input to the loop rather than a page someone remembers to open. The Renovate
PAT gained "Dependabot alerts: read" (the 22:14Z run rewrote the dashboard
without the WARN, and raised nothing: the indirect rule), and
`renovate.json5` gains `vulnerabilityAlerts: { enabled: true }`, the setting
Renovate's own `security:only-security-updates` preset rests on: applied
with `force` to the vulnerable dependency, so a reported alert opens a fix
PR to the lowest fixed version, `[SECURITY]`, outside the limits, whatever
the dependency's scope. Declining a fix is a dismissal in GitHub with its
reason, the not-affected record for repository dependencies (register M25);
a dismissed alert opens nothing. For these two the fixes are taken, a
CI-proven bump costing less than a defended analysis: spdystream's is a
parser hardening; otel's may need its sibling modules to move with it, and
the Go job will say. A `k8s.io` alert would likewise arrive as a PR, red if
the family must move together, visible where it used to be silent.

## 2026-10-01: the valkey chart's standalone breakage is filed (#264), found on the way to #247's fix

The owner filed
[valkey-io/valkey-helm#264](https://github.com/valkey-io/valkey-helm/issues/264), open, body the draft
`upstream/2026-09-30-valkey-helm-standalone-config-path.md` from `## Summary`
down. Their Sentinel change (upstream PR 234, merged 2026-09-24, unreleased)
moved `init.sh`'s configuration to `/valkey-conf` and gave only the
StatefulSet the volume; the standalone Deployment's init container dies on
`mkdir` under the default read-only root filesystem and its server still
reads `/data/conf/valkey.conf`. Released 0.12.0, the chart this catalogue
pins, agrees with itself; the bug ships with their next version bump.

Measured, never inferred: `upstream/checks/valkey-helm-standalone-conf-path.sh`
renders the chart at 8d30231 and 0.12.0 from a fresh clone (Deployment:
MISMATCH; StatefulSet and 0.12.0: AGREES) and, given an image, runs the
rendered script as the pod does; a k3s v1.37.0 cluster showed the pod in
`Init:Error` on 2026-09-30. A second review briefed to argue against filing
corrected two sentences before it went out (as uid 1000 a writable root
filesystem gives `Permission denied`, not a stray write; the transcript now
names the Alpine image behind busybox's wording of the error) and found no
duplicate, no fix in flight and no documented step that makes it intended.

Why it matters here: the owner's fix for #247 is upstream PR 263
(`initContainer.image`, defaulting to the Valkey image). Its standalone
e2e cannot pass on their `main` until #264 is fixed, so the PR's cluster
evidence is replica mode. Held back for a day at the owner's call, then
filed once a reviewer testing standalone mode would have hit it.

Next check: an answer on #264 or #263; the compat `review_by` date stays
2026-11-24.

## 2026-10-05: grafana 13.1.7, the three tag-scoped statements move with the release (#246)

Grafana 13.1.7 (Renovate's #246, released 2026-09-29) is a security
release: its changelog names CVE-2026-13719, CVE-2026-13720 and
CVE-2026-81841 as fixed. None of the three ever appeared in a scan of this
image (no mention anywhere under `triage/`), so there is nothing to close
here. Renovate's post-upgrade check re-verified the tarball checksums across
the two origins and dated the authenticity comment in `image/grafana/image.yaml`
2026-10-05.

The bump PR went red for the reason the 13.1.6 bump did (2026-09-18): the
two tempo `fixed` statements and the CVE-2026-42151 `fixed` statement are
scoped to the published tag, `13.1.6-alpine3.23`, which the bump stops
publishing. The VEX product lint refused the three files, and the PR's scan
gate on the 13.1.7 build listed exactly two uncovered findings, CVE-2026-21728
and CVE-2026-28377 on `github.com/grafana/tempo`, the pair those statements
cover. Nothing else was uncovered within the aperture, so 13.1.7 brings no
new finding to decide on.

Measured before moving them: `go.mod` at tag v13.1.7 pins
`github.com/grafana/tempo` at `v1.5.1-0.20260427112133-525d1bab07e0` (line
123) and `github.com/prometheus/prometheus` at `v0.312.0` (line 169), with
no `replace` directive for either; both lines are byte-identical to v13.1.6's.
So the commit-ancestry argument of 2026-08-05 carries unchanged, and the
prometheus fix statement of 2026-08-03 holds as it did for 13.1.1 through
13.1.6. The three statements now name `13.1.7-alpine3.23`, and the
CVE-2026-42151 note says so. The twelve exceptions of 2026-09-03 are not tied
to a tag and stand untouched until their 2026-11-02 review; whether 13.1.7
bundles a newer zipkin datasource was not measured here.

Next check: the gate on the rebuilt 13.1.7 reads the moved statements; the
first nightly after the merge attests them against the new digest.

## 2026-10-08: the live-evidence ledger, seeded from the audit (task 16.1, Req 7.11)

`docs/live-evidence.md` now carries one row per criterion, 153 rows, each
naming the mechanism, its first live exercise, the evidence and how it was
induced. The seed is the audit of 2026-09-27 (the per-step tallies over
1,028 `build.yml` and `rescan.yml` runs, the offline re-verification of the
supported set) extended by what that audit's job data did not cover: the
pull-request histories of `validate.yml`, `chart.yml` and `e2e.yml`, read
back to July for the first time each gate refused something, the issue and
pull request history, and the events since the audit.

What the seed measured, beyond the eleven mechanisms Decision 13 already
named: 114 criteria are exercised, 32 wait for a drill (tasks 16.3 to 16.15),
6 are unexercised with a reason no drill removes (1.18, 2.26, 3.13, 3.15,
4.8, 4.9), and 1 is a defect: 6.55's attested scan reports carry empty
database fields, measured on 2026-09-27 over fourteen manifests and again on
2026-10-08 on the 13.1.7 attestation written by trivy 0.75.0. The ledger
keeps that row as `defect` until an attestation shows the fields filled.

Nature supplied one drill before the drills began: grafana 13.1.7 (#246,
published 2026-10-06 by the scheduled build, run 37457046807) bundled the
zipkin datasource at v12.4.8 and apache/thrift 0.24.0, so twelve findings
left the supported digest and the rescan of 2026-10-06 (run 37470485195)
published the first fix clock: twelve fixed, median 30 days to fix. 16.6's
fix clock is therefore exercised; its issue-closure half is not, those
issues having closed at decision time in September.

Two live exercises were found only by placing timestamps side by side: the
automerges. #111 (valkey 9.1.2) merged at 13:19:42 UTC inside Renovate run
33512615078, #252 and #253 inside runs 37575287810 and 37643271339; the
merge record names the token's owner either way, so the run window is the
evidence (3.5, 3.12). The lint-refusal criteria the ledger found never
exercised live (1.11, 1.12, 5.8, 6.19, 9.6, beside those task 16.15 already
lists) join that task's one pull request.

The check: `scripts/lint-live-evidence.sh` in validate.yml holds one row per
criterion, no row for a retired number, a status among the four, a mechanism
and evidence or a reason (thirteen cases in its suite, the last over the real
ledger). Next: task 16.2, the drill definition, which needs the owner's
`drill-app` repository first.

## 2026-10-12: fix by fetch-phase module bump, CVE-2026-78669, golang.org/x/net v0.58.0 (#263, the cert-manager half, on #256)

*Images: cert-manager-controller, cert-manager-webhook, cert-manager-cainjector.
hardened-app's half of #263 is fixed by the toolchain alone (its gate job on
#256 passes); grafana's half is a repackaged upstream binary and is decided
separately; #263 stays open until every repository on it is fixed or
covered.*

GO-2026-6611, created by the Go security team on 2026-10-08: a malicious
HTTP/2 peer opens many streams and sends many small SETTINGS frames carrying
SETTINGS_INITIAL_WINDOW_SIZE, and the client or server spends its CPU
reprocessing them. Fixed in Go 1.26.9 and 1.27.2 and in golang.org/x/net
v0.60.0. HIGH, EPSS 0.0023 (12th percentile), not in CISA KEV. First seen by
the rescan on 2026-10-10 and filed as #263, a day after the stdlib pair of
#258 and #259 (CVE-2026-78667, CVE-2026-97031, same fix versions).

The three cert-manager images carry the vulnerable code twice. The standard
library's bundled HTTP/2 moves with the toolchain: Renovate's #256 (dhi.io
build layer, golang 1.27.1 to 1.27.2) clears it, and the gate on that pull
request's run 38059338277 shows the delta register row M2 asks the reviewer
to read: hardened-app passes outright, and each cert-manager build names
exactly one finding left, `golang.org/x/net@v0.58.0, fixed: 0.60.0`. That
copy is the module v1.21.2's go.mod pins (indirect; each cmd submodule's
go.mod repeats the pin, at lines 163, 82 and 72), so only a pin move retires
it. Upstream has made the move: golang.org/x/net v0.60.0 on master (ceb7b0f)
and on release-1.21 (#9451), both 2026-10-09, beside the Go 1.26.9 toolchain
bump (#9444); no release carries them, and no release issue for v1.21.3
exists today (v1.21.2's, #9237, preceded its release by ten days).

**Decision: fix** (owner's call, 2026-10-12: "most prudent", and it "shows
the usefulness of this product"). The reach order's first rung, through the
lane the 2026-09-02 entry established and the 2026-09-18 entry retired: a
`go/bump@v2` step in each definition's fetch phase, work-dir the cmd
submodule the binary resolves through, `golang.org/x/net@v0.60.0` with its
`# renovate:` marker (Req 7.6), `download: true`, `tidy: true`. Minimal
version selection makes the pin a floor: a later upstream requirement wins,
an accidental downgrade cannot happen. x/net v0.60.0's own go.mod requires
Go 1.26 and x/crypto v0.57.0, x/sys v0.48.0, x/term v0.46.0, x/text v0.42.0,
which the bump carries along. The Renovate manager suite now holds each live
cert-manager definition to exactly that one marked pin, watched red before
the step went in; the step itself cannot be rehearsed from this environment
(no module proxy, no dhi.io), so the pull request's scan gate is its test,
as it was on 2026-09-02.

Why not the other rungs. Not affected: the vulnerable symbols are the HTTP/2
client and server flow-control paths (GO-2026-6611 lists
`Transport.newClientConn`, `Server.serveConn` and the `outflow` functions
among them); nobody measured them unreachable, a reachable symbol forbids
the statement (Req 6.14) and a module-level result is unmeasured (Req 6.16).
Transfer under an exception would have been honest but ships the copy until
v1.21.3. Waiting undecided was within the ceiling (3 of 90 days) and kept
the gate red on #256 and on every cert-manager rebuild.

**Exit condition:** drop the step from all three definitions when an
upstream release pins `golang.org/x/net` at v0.60.0 or newer (release-1.21
already does, so v1.21.3 is the expected release); the Renovate release PR
for that version is the reminder, this entry is the record.

**Machine-readable form:** a `fixed` statement scoped to `1.21.2-alpine3.23`
with subcomponent `pkg:golang/golang.org/x/net`, per the CVE-2026-56854
precedent, added once this pull request's gate shows the finding gone from
the three builds (the run is recorded here when it does); digests published
before the bump genuinely carry v0.58.0 and are outside its scope.

**Measured, 2026-10-12:** on the pull request's run 38277598545 (head
85a6d32) the scan gate passed on all three cert-manager builds with nothing
uncovered within the aperture, where run 38059338277 had named the x/net
finding on each; hardened-app passed as before and grafana failed on its
twelve, which are the next decision. validate, chart and e2e were green,
the Renovate suite holding the three new markers (20 in all). The `fixed`
statement `triage/vex/CVE-2026-78669.openvex.json` is in the same pull
request. Next check: the first nightly after the merge attests SBOMs that
list golang.org/x/net v0.60.0, and the rescan's status rows for the three
repositories flip to fixed while #263 stays open for grafana.

## 2026-10-13: 13.1.7, the twelve findings of the Go 1.26.9 wave (grafana half of #258, #259, #263; on #256)

*Image: grafana. Decisions taken one at a time on 2026-10-13 (owner's calls
through the session's decision page, then in chat). Every number below was
measured on the published 13.1.7 amd64 image (tag 13.1.7-alpine3.23, platform
manifest sha256:6656a754…, the grafana layer sha256:1b5c2431…), pulled by
digest and read in place: `go version -m` for toolchain and module versions,
`go tool nm` for the server, which keeps its symbol table (503,143 symbols),
and the pclntab read with Go's own `debug/gosym` for the two stripped plugins
(36,903 functions in zipkin, 47,222 in elasticsearch), with `strings` as the
second reader. The gate on #256 reported the identical twelve on run
38278927825 (head cff09fa) and again on run 38366092741 (head 375f846).*

**What the three are.** All from the Go security team's 2026-10-08 batch,
fixed in Go 1.26.9 and 1.27.2, none listed by CISA:

| CVE | Report | Where | Vulnerable symbol | Fixed |
|---|---|---|---|---|
| CVE-2026-78667 | GO-2026-6609 | `net/http` | `parseRange`, reached through `ServeContent`, `ServeFile`, `ServeFileFS`, `fileHandler.ServeHTTP`, `fileTransport.RoundTrip`: a Range header with thousands of pieces burns CPU | go1.26.9 |
| CVE-2026-97031 | GO-2026-6607 | `crypto/tls` | `decodeInnerClientHello`: repeated ECH outer extension references exhaust a TLS server's memory | go1.26.9 |
| CVE-2026-78669 | GO-2026-6611 | `net/http` and `golang.org/x/net/http2` | seventeen flow-control symbols (`outflow`, `serverConn`, `Transport.newClientConn`, `clientConnReadLoop`, ...): many small SETTINGS frames burn CPU on either side | go1.26.9, x/net v0.60.0 |

HIGH all three; 78667 and 97031 carry CVSS 7.5 (GHSA-f4xw-m386-m277,
GHSA-hq7w-2xrq-wp2j), no EPSS score yet; 78669 has EPSS 0.0023 (12th
percentile). Denial of service each, no data access. 78669's cert-manager half
was fixed by the fetch-phase bump in the 2026-10-12 entry; the lane does not
exist for grafana, which repackages the official release tarball and compiles
nothing (`image/grafana/image.yaml`).

**Where they sit.** Three Go binaries, each carrying the three stdlib
findings and the x/net one, which is the gate's twelve:

| Binary | Built with | x/net | 78667 `parseRange` (+5 callers) | 97031 `decodeInnerClientHello` | 78669 stdlib (17) | 78669 x/net (17) |
|---|---|---|---|---|---|---|
| `bin/grafana` (13.1.7) | go1.26.6 | v0.58.0 | present (2, 3, 2, 1) | present | 13 of 17 | 13 of 17 |
| `plugins-bundled/zipkin/gpx_…` (v12.4.8, built 2026-09-10, stripped) | go1.26.7 | v0.58.0 | absent, all six | present | 17 of 17 | 0 of 17 |
| `plugins-bundled/elasticsearch/gpx_…` (v12.9.0, built 2026-09-16, stripped) | go1.26.7 | v0.58.0 | absent, all six | present | 17 of 17 | 0 of 17 |

The four flow-control symbols absent from the server (`outflow.available`,
`outflow.setConnFlow`, `outflow.take`, `ClientConn.addStreamLocked`) are
small enough to be folded into their callers; the thirteen present settle
the question. In the plugins the `x/net/http2` package is linked for its
`Framer` and `hpack` types, which gRPC uses, and for nothing of the server,
client or flow-control kind: no `serverConn`, `ClientConn`, `Transport` or
`outflow` receiver appears at all, so inlining cannot hide an absent call
chain there either.

**The rungs, once for all twelve.** Fix: closed, no build to bump; a
from-source grafana definition would be a new archetype and is its own
decision, not a same-day route. Avoid: impossible for the server, available
and declined for the plugins for the 2026-09-03 reason (a drop-in Grafana
keeps its datasources). Not affected: decided per binary below. Accept would
deny that upstream is fixing every one of these; it is, so every entry is a
transfer. One re-decision date for the round, 2026-12-12, sixty days from
the decisions, inside the ninety-day HIGH ceiling, as the 2026-09-03 round
did. The owner's standing rule, stated with the decisions: a transfer is only
complete with an actionable item upstream, a ticket the owner opens from a
drafted text; nothing goes upstream without that approval.

### TRANSFER: the server binary, four findings, waiting on 13.1.8

`bin/grafana` carries all three CVEs and the HTTP/2 one twice. Every
vulnerable symbol is present in its symbol table: `parseRange` with
`serveContent`, `ServeContent` and `ServeFile` above it; `decodeInnerClientHello`
beside `(*Conn).processECHClientHello` and the server handshake; thirteen of
the seventeen flow-control symbols in each copy. Present forbids
`not_affected` (Req 6.14), and nothing was measured finer than presence.

Upstream has done the work: Grafana merged Go 1.26.9 (#134622) and
`golang.org/x/net` v0.60.0 (#134613) on `release-13.1.8` on 2026-10-09,
beside the same bumps on main and the other maintained lines. No 13.1.8 has
been cut; 13.1.7 is from 2026-09-29, and the two previous patch releases came
a fortnight apart.

**Decision: transfer** (owner's call, 2026-10-13, expiry 2026-12-12). Three
entries on path `usr/share/grafana/bin/grafana`: CVE-2026-78667 and
CVE-2026-97031 on `pkg:golang/stdlib`, CVE-2026-78669 on both
`pkg:golang/stdlib` and `pkg:golang/golang.org/x/net` (one entry per id and
path, Req 6.25). Tracker: the merged release-branch pull requests; no timing ticket is
opened, the cut is the only step left. The bundling half of the same release
is grafana/grafana#131863, seconded below.

**Exit condition:** the Renovate pull request for grafana 13.1.8 drops the
three entries; its gate shows the four server findings gone.

### TRANSFER: the two plugins and the Range-header CVE, absent code and no way to say so yet

In both plugin binaries `net/http.parseRange` is absent, and so is every
function that reaches it: `ServeContent`, `ServeFile`, `ServeFileFS`,
`(*fileHandler).ServeHTTP`, `(*fileTransport).RoundTrip`, all 0 in the pclntab
and in `strings`. A datasource backend answers the host over gRPC and serves no
files; the compiler dropped the whole path. This is the structural case the
2026-09-18 xDS decision made, one level finer: function names rather than
package paths.

The statement cannot be written today. A `not_affected` statement scopes by
package, never by binary: Req 6.19 keeps the subcomponent purl versionless,
and `compile-vex.sh` merges every decision about one (finding, package) across
binaries into a single statement. `pkg:golang/stdlib` is also the server's
package, where `parseRange` is present, so a statement for the plugins would
silence the server's finding and be false there. Two routes were put to the
owner: transfer now and a tag-scoped statement once 13.1.8 moves the server
past the bug and the plugins are the only carriers left, or amend Req 6.19 to
admit a versioned subcomponent when two binaries carry one package at two
versions (the plugins' 1.26.7 against the server's 1.26.6), a spec, lint,
compiler and measurement change.

**Decision: transfer, the first route** (owner's call, 2026-10-13: "Transfer
as suggested as option 1"; expiry 2026-12-12). Two entries on
`pkg:golang/stdlib`, paths `usr/share/grafana/data/plugins-bundled/zipkin/*`
and `…/elasticsearch/*`, each saying in its `blocked` that the code is absent
and why the statement waits. A transfer of nothing is the honest record the
lane can hold for it today.

**Exit condition:** at 13.1.8, if the bundled plugins are still built below
go1.26.9, replace the two entries with one `not_affected` statement scoped to
the 13.1.8 tag, `vulnerable_code_not_in_execute_path`, subcomponent
`pkg:golang/stdlib`, citing this entry's measurement; if the bundles have moved
too, drop them.

### TRANSFER: the two plugins and the x/net copy of CVE-2026-78669, absent flow control

The plugins link `golang.org/x/net` v0.58.0, and Trivy names the module. What
they link of `x/net/http2` is the frame layer: `(*Framer).ReadFrame`, the
frame types and `hpack`, which gRPC uses underneath its own transport. None of
the seventeen symbols GO-2026-6611 names is present, and no method of
`serverConn`, `ClientConn`, `Transport` or `outflow` appears, so no caller
could carry an inlined copy.

The same scoping bar applies, with less to lean on: the server carries the
same module at the same version with thirteen of the seventeen present, so a
package-scoped statement cannot separate the two, and there is no version
difference to scope by. The entry for this finding shares the stdlib copy's
entry on each plugin path (both purls on one entry, Req 6.25), and this
sub-entry is the record of the x/net half.

**Decision: transfer** (owner's call, 2026-10-13, expiry 2026-12-12), the
absence on record.

**Exit condition:** at 13.1.8 the server moves to x/net v0.60.0 and the
plugins become the only carriers of v0.58.0; a `not_affected` statement scoped
to that tag, subcomponent `pkg:golang/golang.org/x/net`, becomes writable on
this measurement. The elasticsearch upstream already carries v0.60.0 on main
(#447, 2026-10-09); a release and a bundle retire its half outright.

### TRANSFER: the two plugins, stdlib HTTP/2 and the ECH parser, four findings

Both plugins carry all seventeen flow-control symbols of the standard
library's bundled HTTP/2 and `crypto/tls.decodeInnerClientHello`, with
`(*Conn).serverHandshake` and `hashicorp/go-plugin.generateCert` beside it:
go-plugin's certificate generation for its automatic mTLS is linked, so a TLS
server handshake inside the plugin is a live path, not a dead one. Whether
the HTTP/2 server or client code ever runs in a plugin is not measurable in
a stripped binary (Req 6.16), and a present symbol forbids the statement
anyway (Req 6.14). Reachability is not claimed.

Upstream state. zipkin: the shipped v12.4.8 was built 2026-09-10 with
go1.26.7; the newest release, v12.4.9 (2026-09-28), predates the Go fix;
`main` still says `go 1.26.7` and pins x/net v0.59.0; #94 is open from the
first round and #100 (2026-08-31) names the same stale-bundle problem.
Renovate's #109 (2026-09-25, refreshed 2026-10-13) carries x/net v0.60.0
with every check green and no review, so the x/net half has a live pull
request; the Go bump has none.
elasticsearch: the shipped v12.9.0 was built 2026-09-16 with go1.26.7; the
newest release, v12.9.2 (2026-10-06), predates the fix; `main` moved x/net to
v0.60.0 on 2026-10-09 (#447) but still says `go 1.26.7`; the release-please
pull request #448 (2026-10-09) would ship #447 as 12.9.3; no tracker existed
for the Go bump. On the Grafana side, grafana/grafana#131863 (2026-08-31,
labelled security and build-packaging) already names the bundling lag, with
a maintainer's acknowledgement on 2026-09-23 that bundled versions resolve
at build time; it is the item to second for the rebundle, not a new ticket. A fix needs two steps nobody here controls: each plugin
rebuilt with go1.26.9 or newer and released, then a grafana release that
bundles that build.

**Decision: transfer** (owner's call, 2026-10-13, expiry 2026-12-12). Four
findings, carried by four entries: CVE-2026-97031 on `pkg:golang/stdlib` and
CVE-2026-78669 on both purls, per plugin path. Trackers: zipkin stays on #94,
which the owner extends with this round, #109 carrying the x/net half;
elasticsearch gets the owner's new issue for the Go bump,
grafana-elasticsearch-datasource#450 (filed 2026-10-13 from the draft), the
`issue:` of its three entries, #448 carrying the x/net half.

**Exit condition:** a grafana release whose bundled plugin reports go1.26.9
or newer in `go version -m`; the Renovate pull request for that release is the
reminder, this entry the record.

### Measured, and what govulncheck says about a stripped binary

govulncheck was asked for, as the tool of record (Req 6.13), and it could not
be installed the usual way: `proxy.golang.org`, `golang.org` and the vulnerability
database host are all outside the devcontainer's allowlist. It was built from
the module cache instead (`golang.org/x/vuln@v1.4.0`, x/tools v0.45.0 and a
cached telemetry pseudo-version swapped in by `replace`), and fed a local
database assembled from the three reports in `golang/vulndb` (`data/osv/`,
plus the three index files), `-mode=binary -db file://…`.

On the server its symbol results agree with the symbol table: three
vulnerabilities, every trace a present symbol. On the two plugins it printed
symbol results that name `net/http.ServeContent`, `ServeFile`, `ServeFileFS`
and the x/net `ClientConn` methods as found, in binaries whose function tables
contain none of them. Its own source explains it: when the ELF symbol table is
missing, `internal/vulncheck/binary.go` substitutes every known vulnerable
symbol of each affected package ("we report vulnerabilities at the go.mod-level
precision", golang/go#57764) and renders that under `=== Symbol Results ===`.
That is the "not measured" row `scripts/govulncheck-report.sh` already
reserves for a stripped binary, and this round confirms the reading: a
govulncheck symbol hit on a stripped plugin is silence, not absence, and not
presence either. The pclntab read is the finer instrument, and it is the Go
toolchain's own (`debug/gosym` over `.gopclntab`, no symbol table needed).
Controls: the stdlib HTTP/2 names were found in all three binaries, so the
reader does find names in the stripped ones; in the plugins the x/net frame
names were found while the flow-control names were not.

Trivy could not be rerun locally: its database refresh is blocked the same
way, and the cached database (2026-09-10) predates the three reports. The
count of twelve is the gate's own, from both runs named above; the split per
binary is this entry's, from the binaries.

**Downstream record, 2026-10-13:** #258, #259 and #263 carry the
`transfer-upstream` label and a decision comment each with the per-binary
table, so every upstream text can point at them; the texts are drafted under
`triage/upstream/2026-10-13-*` with the measurement script
`checks/grafana-go-wave-symbols.sh`.

**Posted upstream, 2026-10-13:** the comments on grafana/grafana#131863,
zipkin #94 and #109 and elasticsearch #448, and the new issue
grafana-elasticsearch-datasource#450, all from the drafts, each pointing back
at #258, #259 and #263. With that the nine entries are complete and the round
is committed on #256, whose gate should then have nothing uncovered on
grafana; the run is recorded here when it does. At 13.1.8: drop the three server entries, write the two
tag-scoped statements if the bundles still lag. Housekeeping for a later
commit: the twelve zipkin entries and the two server entries of 2026-09-03
have matched nothing since 13.1.7 (the 2026-10-08 entry's fix clock) and are
due for the retirement the 2026-09-03 round modelled.

**Measured, 2026-10-13:** on the pull request's run 38380831106 (head 47bb9b0) the
scan gate passed on grafana with nothing uncovered within the aperture, where
runs 38278927825 and 38366092741 had named the twelve; cert-manager and
hardened-app passed as before, and the build gate, the e2e gate, the render
and policy gate and the lint battery were green. The nine entries suppress
what they claim and nothing else: the twelve were the only uncovered findings
on grafana before them.

## 2026-10-18: the drill definition joins the catalogue, two findings decided (task 16.2)

*Image: drill-app, the live-drill fixture: `mm-weber/drill-app` v0.1.0 at
b7868d7a6f41a8dc2181bd874776cf4976d11591, a copy of hardened-app whose go.mod
pins `github.com/gorilla/handlers v1.2.1` and `github.com/golang-jwt/jwt/v5
v5.2.1` on purpose. Pull request #286, conductor track
`drill-definition_20261017`, design Decision 14's pull request 1: the
definition, the active-set entry and the catalogue's first proof of kind none
(`catalogue-policy.yaml`, reason "live-drill fixture, never installed by design
(task 16.2)"), printed by the probe lint on every validation run (Req 5.9; run
39107650952). No chart deploys it and none ever will; task 16.16 retires it.
Decisions taken one at a time on 2026-10-18, the owner's calls in chat on the
evidence below.*

**Two runs.** The first (39106821681, head 7787f95) failed in the frontend's
test step before any scan: build-stage `runs:` steps have no egress
(docs/CONVENTIONS.md, measured 2026-07-26), so the archetype's `go test ./...`
could not fetch the drill's two modules; the step was dropped with a comment,
the cert-manager precedent (`go/build@v1` fetches the modules itself), commit
5d6beff. The second (39107650953, job 117616899700) built the image, ran the
Trivy scan, the VEX portability block, govulncheck, the Grype second opinion and
the exception tiers against KEV (the feed reachable, no exception yet), and the
scan gate failed by name:

> drill-app: 2 uncovered within the aperture (1 CRITICAL, 1 HIGH; Req 6.1):
> CVE-2017-20146 (CRITICAL github.com/gorilla/handlers@v1.2.1, fixed: 1.3.0);
> CVE-2025-30204 (HIGH github.com/golang-jwt/jwt/v5@v5.2.1, fixed: 5.2.2). Four
> ways out, strongest first: avoid (drop the component) · fix (version bump,
> Req 6.5) · prove it does not apply (OpenVEX in triage/vex/, Req 6.4) · accept
> or transfer for a bounded time (triage/accepted-risk/drill-app.yaml, Req 6.7).
> An expired exception counts as uncovered.

**Reachability (Req 6.13).** govulncheck v1.6.0 in binary mode on
`usr/local/bin/drill-app`, whose symbol table the definition keeps (`-w` only,
no `-s`), from the run's step summary:

| Level | Advisory | Aliases | Module | Version | Package | Symbol |
| --- | --- | --- | --- | --- | --- | --- |
| symbol | GO-2020-0020 | CVE-2017-20146, GHSA-jcr6-mmjj-pchw | github.com/gorilla/handlers | v1.2.1 | github.com/gorilla/handlers | ServeHTTP |
| symbol | GO-2025-3553 | CVE-2025-30204, GHSA-mh63-6h87-95cp | github.com/golang-jwt/jwt/v5 | v5.2.1 | github.com/golang-jwt/jwt/v5 | ParseUnverified |

Both at symbol level, and the source says why: `handlers.CORS(...)` wraps the
drill's mux, so `ServeHTTP` is on every request's path; `/whoami` calls
`jwt.Parse`, which reaches `ParseUnverified`. Symbol level forbids a
`not_affected` statement (Req 6.14).

**The rungs, once for both.** Mitigate: a fixed release exists for each
module (handlers 1.3.0, jwt 5.2.2) and is declined on purpose; the findings are
the drill's reason to exist, and their removal is drill 16.6. Avoid: dropping
the CORS middleware or the token parser is possible and declined for the same
reason. Not affected: forbidden, see above. Transfer: there is no upstream but
the owner's own repository. What is left is accept, time-boxed within each
finding's ceiling (`catalogue-policy.yaml` triage: 30 days for a CRITICAL, 90
for a HIGH, 14 for anything CISA lists; CISA lists neither on 2026-10-18, the
gate's tiering step having passed against the live feed).

### ACCEPT: the drill's CRITICAL, gorilla/handlers CORS ServeHTTP, reachable by design

CVE-2017-20146 (GO-2020-0020, GHSA-jcr6-mmjj-pchw; CRITICAL, CVSS 9.8 in the
advisory database as read on 2026-10-15 when the module was chosen) sits in
`handlers.CORS`'s `ServeHTTP`, the middleware the drill wraps every request
in. Reachable, by construction.

**Decision: accept** (owner's call, 2026-10-18, expiry 2026-11-17, the CRITICAL
ceiling in full). One entry on path `usr/local/bin/drill-app`, purl
`pkg:golang/github.com/gorilla/handlers` (versionless, as the lane's entries
are), published in the drill's OpenVEX document as `affected`; the status page
shows the finding under the exception; nothing installs the image.

**Exit condition:** drill 16.6 bumps the module to 1.3.0 and the finding
leaves the supported digest. Before that, 16.4 re-decides the expiry to four
days out and lets it lapse on purpose, and 16.9 lets an exception expire for
the fail-closed release gate; each re-decision is its own entry here.

### ACCEPT: the drill's HIGH, golang-jwt ParseUnverified, reachable by design

CVE-2025-30204 (GO-2025-3553, GHSA-mh63-6h87-95cp; HIGH, CVSS 7.5 in the
advisory database as read on 2026-10-15 when the module was chosen) sits in
`jwt.Parser.ParseUnverified`, which `/whoami` reaches through `jwt.Parse` on
every bearer token it is handed. Reachable, by construction. CISA does not list
it on 2026-10-18 (the gate's tiering step passed against the live feed), so its
ceiling is the HIGH's ninety days; drill 16.3 re-decides this entry against the
fourteen-day KEV ceiling under the substituted feed of drill 16.8, the
attribution trivy cannot supply on its own (measured 2026-10-15).

**Decision: accept** (owner's call, 2026-10-18, expiry 2027-01-16, the HIGH
ceiling in full). One entry on path `usr/local/bin/drill-app`, purl
`pkg:golang/github.com/golang-jwt/jwt/v5`, published as `affected` beside the
first; with both entries in place the gate's third run has nothing uncovered
within the aperture, and the pull request can merge.

**Exit condition:** drill 16.6 bumps the module to 5.2.2 and the finding leaves
the supported digest; 16.3's re-decision replaces this entry's dates first,
its own entry here.

**Published, 2026-10-18 22:40Z** (main's run 39172583475 on the squash
1b941ea, job 117808588141): the release-time scan of the pushed digest passed
(Req 2.8), the fail-closed gate stayed off by the switch, the platform
manifests' scan reports were attested, the OpenVEX document compiled with the
two `affected` statements, everything signed, the three tags applied (Req 2.9,
2.12). The index sha256:53e0c498140406834754957dd5782279201a5529cda6f00f6cacc5b4685dad83
under `0-alpine3.23`, `0.1-alpine3.23` and `0.1.0-alpine3.23`; platform
manifests linux/amd64 sha256:7d59e3a23bfcd915ed4f4f9183b0914c4524bb357be280b88d14e48bb507bc71
and linux/arm64 sha256:2e19dfd9cdb0e12d2344c85a50717d8ab8ce2da5d7caa85dff8aac6c062352d2,
each with its `.sig` and `.att` beside the index's. Read anonymously on
2026-10-19 with a pull token, the visibility invariant's own method: the
package came out public on its first publish, nothing for the owner to flip.
Renovate's dashboard listed `image/drill-app/image.yaml` with `mm-weber/drill-app
v0.1.0` by the next morning (the tracking scope, Req 1.14). The first rescan
after the publish had not run when this was written; what it does with the two
findings on the supported digest is recorded below once observed, never
predicted.

**The first rescan after the publish, 2026-10-19 08:28 to 08:48Z** (run
39223026946, dispatched by the owner; job 117962583384): the enumeration
listed the drill's three tags, every platform manifest was scanned, the
invariants held with the new package public (Req 2.21, 2.24), today's reports
were attested, the authenticity signals, the VEX portability block and the
consumer smoke test passed over the supported set, and the posture invariants
held. No issue was filed for drill-app: both findings arrived already decided,
and the issue set had nothing new, so the filing step did not run (Req 6.3's
mechanism stays exercised by nature, not by this drill). The status issue
(#151) shows two rows for drill-app: CVE-2017-20146, CRITICAL, KEV no,
`decided (affected)`, first seen 2026-10-18, "accept, accepted risk until
2026-11-17"; CVE-2025-30204, HIGH, KEV no, `decided (affected)`, first seen
2026-10-18, "accept, accepted risk until 2027-01-16"; the published status data
carries each exception's statement with its binary and expiry. The same run
opened the fourteen-day expiry warnings for the grafana exceptions of
2026-09-03 (ten annotations, expiring 2026-11-02), as the calendar foresaw;
nothing to do with the drill. Task 16.2 ends here; 16.4 is the first drill
that moves these two entries.

**What the drill found.** The gate refuses what the fixture carries: the first scanned run named both seeded findings with their fixed versions and the four ways out (Req 6.1), and govulncheck's binary mode placed each at symbol level, which forbids a `not_affected` statement (Req 6.14) and leaves accept within the ceilings (30 days for the CRITICAL, 90 for the HIGH, CISA listing neither). The release compiled the two entries as `affected` statements and signed them, the package came out public on its first publish with nothing for the owner to flip, and Renovate listed the definition by the next morning (Req 1.14). The first rescan filed no issue, both findings having arrived decided, so Req 6.3's mechanism is exercised by nature, not by this drill. One deviation: build-stage steps have no egress, so the archetype's `go test` step was dropped, the cert-manager precedent.

## 2026-10-19: grafana deactivated, the switch exercised live; twelve moot exceptions retired

*Image: grafana. The owner's call of 2026-10-19, pull request #290, conductor
track `retire-grafana_20261019`: the catalogue stops standing behind new grafana
builds, by the documented switch and nothing more (docs/CONVENTIONS.md,
"Deactivating a definition means removing its line, and only that"). The
switch had never been exercised live; a real definition exercises it for the
ledger's rows 1.15 and 1.16.*

**Four levels, one chosen.** Deactivate: the line leaves the active set, the
directory and the chart stay, everything published keeps its tags, signatures,
attestations and daily planes, and the supported digest keeps its issues and
clocks. Remove from the catalogue (task 16.16's shape): directory and chart
deleted too, the daily enumeration no longer sees the repository. Revoke: a
digest that must not be used, the runbook. End of life with deletion: not in
the spec, SECURITY.md promises that nothing is deleted. Level one, this entry.
The four are tabled in the track's spec.

**What changed on the merge.** `grafana` left `active_set` in
`catalogue-policy.yaml`; nothing under `image/grafana/` or `chart/grafana/`
moved. The tracking block of `renovate.json5` re-rendered to ignore
`image/grafana/**` and `chart/grafana/**` (`scripts/render-tracking.sh`,
Req 1.14, 3.2). The lints on the merge: `7 active definition(s), 1 inactive, 4
chart director(ies) with a deploys list` and `7 active definition(s): 6 covered
by 3 probe registration(s), each executed once per install, 1 declared none`;
the e2e components cert-manager, hardened-app and valkey. A change under
`image/grafana/` without the line back now fails validation by name (Req 1.16,
measured in a scratch copy on 2026-10-19: `image/grafana/image.yaml:
image/grafana/ is not in the active set, so this change cannot be built,
tested or published; activate the definition in this pull request (active_set
in catalogue-policy.yaml) or leave it frozen (Req 1.16)`).

**What did not change.** The supported digest sha256:89c5680a868b (13.1.7)
under `13-alpine3.23`, `13.1-alpine3.23` and `13.1.7-alpine3.23` stays
pullable with its signatures and attestations; the daily enumeration, scans,
re-attestation, admission proof and visibility invariant keep running over it;
its findings keep every status lane except the fix, because no release will
move its tags again. Reactivation is the line added back.

**The twelve moot exceptions, retired.** The 2026-09-03 round's entries
(zipkin plugin: CVE-2026-39822, CVE-2026-33818, CVE-2026-39821,
CVE-2026-46600, CVE-2026-56853, CVE-2026-56858, CVE-2026-56859,
CVE-2026-56860, CVE-2026-56862, CVE-2026-84304; the server binary:
CVE-2026-43871, CVE-2026-84304) had matched nothing since 13.1.7 (the
2026-10-08 entry's fix clock; the 2026-10-13 entry's measured paragraph).
The status issue (#151) records each as fixed on 2026-10-06, thirty days from
the decision, and they had entered their fourteen-day expiry window on
2026-10-19 (ten annotations on run 39223026946). Removed from
`triage/accepted-risk/grafana.yaml` with their comment blocks, the shape the
2026-09-18 entry set; the file's header says so.

**What stays open, named here so it is not forgotten.** The nine transfers of
2026-10-13 (CVE-2026-78667, CVE-2026-97031, CVE-2026-78669 across the server
and the two plugins, expiry 2026-12-12) lose their planned exit, a grafana
13.1.8 build; on 2026-12-12 the honest re-decision is accept, no build will
fix this image, or level two. Five undecided HIGH findings in the same digest,
all in `github.com/getkin/kin-openapi` v0.144.0 (CVE-2026-100351 to
CVE-2026-100354, #274 to #277, first seen 2026-10-16; CVE-2026-100349, #287,
first seen 2026-10-18; fixed upstream in 0.146.0 to 0.149.0), on their
ninety-day clocks: the owner's calls, one at a time, outside this track.

**Exit conditions.** The first inactive day's evidence (no grafana build job,
the rescan's inactive-digest check naming one definition, Renovate's #279
refused by the lint and closed) goes into this entry's addendum and the
ledger's rows 1.15 and 1.16; task 16.11's drill keeps its own twist, the
proofs entry and the 1.19 branch.

**The first inactive day, part one (2026-10-19, 16:50 to 17:00Z).** The squash
04c6eeb merged at 16:50:10Z. Main's push build (run 39288882482) ran the
affected-definitions job, named nothing to build, skipped the matrix job and
passed its gate in nineteen seconds; the chart run (39288882379) and the
validate run (39288882400, the fourteen lints over the inactive state) green.
The registry, read anonymously at 16:56Z: `13-alpine3.23`, `13.1-alpine3.23`
and `13.1.7-alpine3.23` on sha256:89c5680a868b, the digest the status issue's
baseline lists for them; nine plain tags and 181 attestation planes, none new.
The bump refused: the rendered ignore paths now take `image/grafana/**` out of
Renovate's extraction, so the bot will prune #279 rather than rebase it (its
15:23Z run, 39277512324, had already failed before the merge on a docker exit
1, cause unread). The case came the way task 16.11 words it: drill #291 (a
draft, never merged) replayed Renovate's commit f6f89f8, the real 13.1.8 bump,
unchanged onto main; validate run 39289979209 failed at the active-set step in
twelve seconds with `lint-active-set: image/grafana/image.yaml: image/grafana/
is not in the active set, so this change cannot be built, tested or published;
activate the definition in this pull request (active_set in
catalogue-policy.yaml) or leave it frozen (Req 1.16)`, and its build run
39289978981 left grafana out of the matrix by name with the gate green: the
preventive branch of build.yml's affected-definitions job, never run while
every definition was active (Req 1.15). Ledger row 1.16 flips to exercised on
this. Part two, the nightly, the rescan's inactive-digest check and Renovate's
handling of #279, follows.

**The first inactive day, part two (2026-10-19 21:19Z to 2026-10-20 12:17Z).**
Renovate's two failed runs had one cause, its token: `RENOVATE_TOKEN` had
expired on 2026-10-19; the owner regenerated it and re-ran 39323363043 at
21:17Z (attempt 2, green). #279 autoclosed as a stale branch under the
rendered ignore paths, the dependency dashboard (#5) lists nothing of
grafana, and the scheduled run of 04:14Z (39368498446) was green again. At
21:49Z the owner dispatched build.yml blank (run 39330433276): the dispatch
path never runs the publish-on-change comparator (register row M17), so this
was a release, seven definitions rebuilt and republished, 21 tags moved to
new digests, grafana absent from the matrix and its three tags where they
were. The nightly of 2026-10-20 09:40Z (run 39402331027) named the same seven
and failed at every definition's dhi.io login, `unauthorized`, before any
build: the `DHI_TOKEN` secret was no longer accepted where the same step had
passed at 21:49Z, the registry answering; nothing built, nothing moved. The
rescan of 11:47Z (run 39417467219, the first after the merge) passed its
inactive-digest check with grafana the one inactive definition and its three
tags the comparison against the previous status (the branch for a missing
previous status annotates the run with a warning; none did), the first run
of that check with something to check since it began on 2026-09-09. The
status issue (#151), re-rendered at 12:12Z, carries grafana on
sha256:89c5680a868b under `13-alpine3.23`, `13.1-alpine3.23` and
`13.1.7-alpine3.23` while the six other repositories moved to the release's
digests; its grafana findings as before, five undecided and the transfers to
2026-12-12; the fixed table keeps the twelve retired exceptions' last
decision as history. The registry, read anonymously at 12:17Z: the same three
tags on the same digest, nine plain tags and 181 planes, none new. Ledger row
1.15 flips to exercised on this, induced by the switch. The track closes.

**The token, closed (2026-10-20 20:45Z to 21:43Z).** The owner rotated
`DHI_TOKEN` and re-ran the nightly's failed jobs (run 39402331027, attempt
2): every dhi.io login green, grafana absent from the matrix as before. The
re-run kept the schedule event, so the comparator ran, found the package set
changed in all seven, `ca-certificates-bundle` 20260909-r0 to 20261020-r0
from the live apk repository, and published all seven (Req 2.16): 21 tags to
new digests again. Verified here by diffing the attested CycloneDX SBOMs of
the amd64 manifests: the dispatch of 2026-10-19 had republished package sets
equal to the digests before it, and the re-run's differ from the dispatch's
by that one package. The nightlies of 2026-10-11 to 2026-10-19 had all ended
equal. Renovate followed with the chart digest pins (#296, #297, #298).

## 2026-10-21: not affected: CVE-2026-100351, the grafana server links no request-validation middleware (#274)

*Image: grafana, inactive since 2026-10-19 and frozen at 13.1.7 (index
sha256:89c5680a868b under `13-alpine3.23`, `13.1-alpine3.23` and
`13.1.7-alpine3.23`: the digest the #256 base bump built on 2026-10-13, run
38383243337, hours after that day's measurement on its predecessor
sha256:6656a754…). Decision taken on 2026-10-21, the owner's call in chat on
the evidence below: the first of the five kin-openapi findings (#274 to #277,
#287) and the first decision on the frozen image. Every number was measured
on the published linux/amd64 manifest sha256:e4f626e9…, pulled by digest and
read in place with the instrument of the 2026-10-13 round: `go version -m`
for the module versions, the pclntab function table read with Go's own
`debug/gosym` for every binary, `go tool nm` on the server, which keeps its
symbol table, and `strings` as the reader for the file table; the script is
`triage/upstream/checks/grafana-kin-openapi-symbols.sh`.*

**What the vulnerability is.** GHSA-23vg-4cjm-66q5, CVSS 7.4 (network, high
attack complexity, no privileges, confidentiality and integrity high), EPSS
0.49 percent (41st percentile), not in CISA's KEV; CWE-289 and CWE-436.
kin-openapi's request-validation middleware, `openapi3filter.ValidationHandler`,
validates a request, its security requirements included, against the
operation its legacy router selects from the decoded `URL.Path`; a downstream
gorilla/mux router configured with `UseEncodedPath()` dispatches on the
encoded `URL.RawPath`. A request such as `/public%2Fstatus` is validated as
the public `/public/status` and dispatched to the protected `/{id}`, and the
rejecting `AuthenticationFunc` is never invoked. Five preconditions, all on
the application: `ValidationHandler.Middleware` as the security gate, an
encoded-path router behind it, a public exact route overlapping a protected
parameterised one after decoding, the same method on both, and a protected
handler relying on the validation layer's decision. Fixed in 0.147.0
(2026-08-18, commit eda80e2): `validateRequest` gains
`checkEncodedPathSeparator`, which routes the escaped path a second time and
refuses when the two operations differ. Trivy names the module at v0.144.0
from the server's build info, fix version 0.147.0, on
`usr/share/grafana/bin/grafana` and on no other binary.

**Where it sits, and where it does not.**

| Binary | Built with | kin-openapi | Functions (pclntab) | kin-openapi functions linked | `openapi3filter` | `routers/legacy` | `routers/gorillamux` | `mux.(*Router).UseEncodedPath` |
|---|---|---|---|---|---|---|---|---|
| `bin/grafana` (symbol table kept, 503,143 symbols) | go1.26.6 | v0.144.0 | 418,865 | 1,126 | 0 functions, 0 symbols of any kind, 0 strings | 0 | 1: `init`, with its three package variables; `NewRouter` absent | present |
| `plugins-bundled/elasticsearch/gpx_…` (v12.9.0, stripped) | go1.26.7 | none | 47,222 | 0 | 0 | 0 | 0 | absent |
| `plugins-bundled/zipkin/gpx_…` (v12.4.8, stripped) | go1.26.7 | none | 36,903 | 0 | 0 | 0 | 0 | absent |

The 1,126 are 1,125 functions of `openapi3`, the schema package, and the
`init` of `routers/gorillamux`. Every entry point of the vulnerable component
is absent from the server: `(*ValidationHandler).Middleware`, `.ServeHTTP`,
`.Load` and `.validateRequest`, the package's `ValidateRequest` and
`NewValidator`, the legacy router's `NewRouter` and `(*Router).FindRoute`, and
`gorillamux.NewRouter`. The symbol table holds no symbol of any kind under
`kin-openapi/openapi3filter`, type descriptors included, and the binary holds
no string containing `openapi3filter`: the pclntab's file table names every
source file the compiler emitted code from, inlined bodies included, so an
inlined copy of any function of the package would have left its file path
behind. The controls hold: `openapi3.(*Schema).VisitJSON` and
`visitXOFOperations` are present in the server and the 2,688
`kin-openapi/openapi3.` strings are its function names; nothing of the kind
appears in the plugins, which link no kin-openapi package, as Trivy's report
also says. `UseEncodedPath` is present in the server because gorilla/mux is
linked for other purposes; the precondition it belongs to is moot without
the middleware in front of it.

Why the module is there: Grafana imports kin-openapi's `openapi3` for the
schema validation of alerting rules
(`apps/alerting/rules/pkg/app/validation/openapi.go` at v13.1.7,
`schema.VisitJSON`) and `openapi2conv` in a build script that is not
shipped; GitHub code search finds no import of `openapi3filter` anywhere in
grafana/grafana or the grafana organisation. The `routers/gorillamux` import
reaches the server through grafana-plugin-sdk-go's experimental e2e storage
package, whose router construction the linker dropped with everything else
of the package but its `init`.

**What govulncheck could measure: nothing.** The Go vulnerability database
has no report for this CVE: golang/vulndb#6769, filed 2026-10-15, is open and
triaged. govulncheck in binary mode applies reports, and the pull request
gate's run (Req 6.13) never fires for an inactive definition. The symbol
table is the instrument, as it was on 2026-10-13, and this time it is the
stronger case: not a present symbol with an absent caller, but an absent
package.

**The rungs.** Fix: closed. The image is frozen, and no 13.1 release carries
the fix anyway: Grafana 13.1.8, released 2026-10-13, still pins kin-openapi
v0.144.0 (its `release-13.1.8` go.mod), and only `main` has moved, to
v0.149.0. Avoid: nothing to drop; the schema package is in use. Not affected:
writable in the strong direction. The server is unstripped and every entry
point of the vulnerable component is absent, so Req 6.14 is satisfied, and
Req 6.15's structural basis holds: the image's entrypoint, `bin/grafana`,
never starts kin-openapi's request-validation middleware, which it does not
link. Transfer: nothing to wait for. Accept: not needed.

**Decision: not affected, vulnerable code not in the execute path, scoped to
the release** (owner's call, 2026-10-21).
`triage/vex/CVE-2026-100351.openvex.json`: product
`pkg:oci/grafana@13.1.7-alpine3.23`, subcomponent
`pkg:golang/github.com/getkin/kin-openapi`, a tag-scoped statement because
the claim rests on what this build links (the README's second row), and the
tag is the whole story for a frozen image. No version-independent note: a
future Grafana may import the middleware, and no future Grafana will be
built here.

**How it is proved.** The pull request gate builds nothing for this change:
grafana leaves the matrix as inactive (Req 1.15), so no scan on the pull
request applies the statement. Proved locally instead, before the merge: the
statement compiled for the supported digest with its three tags and both
platform manifests (`scripts/compile-vex.sh`, Req 6.28 to 6.30: six
statements compiled for grafana, eight products of other images dropped),
then `scripts/scan-image.sh` on the pulled linux/amd64 manifest with Trivy
0.72.0 and the vulnerability database of 2026-10-21 07:13Z. With the
compiled document CVE-2026-100351 is suppressed as `not_affected` from
`grafana.openvex.json` and the other four kin-openapi findings stay
reported; with an empty document directory all five are reported. The
statement suppresses what it claims and nothing else. The first rescan after
the merge then compiles it for the supported digest, scans the two platform
manifests, re-attests the changed document (Req 6.43), and closes #274 on
evidence with the `resolved:not_affected` grade (Req 6.53, 6.56); the status
issue's row moves from undecided to decided.

**The run.** Rescan run 39770244509, dispatched by the owner on 2026-10-22 at
11:23Z on cbf4042 and the first run carrying all three kin-openapi statements,
compiled eight statements for the supported digest, re-attested the document
on the index and both platform manifests, and closed the issue at 11:38Z with
`resolved:not_affected`, naming the statement as the covering artifact on both
manifests; the status row reads decided (not_affected). One detour on the way:
the #299 merge had closed the issue by itself on 2026-10-21 at 12:03Z, through
the word "closes" before the issue number in the pull request description,
which GitHub reads as a closing keyword, and the rescan of that day (run
39596066546, checked out before the merge) saw the finding still reported and
reopened it at 12:19Z (Req 6.57), as specified. Descriptions and commit
messages in this repository therefore never place a closing keyword before an
issue number: the rescan closes cve issues on evidence, and a merge must not
pre-empt it.

**The other four.** By their advisories, CVE-2026-100349 (#287, a nil-pointer
panic in `openapi3filter.ValidateResponse`) and CVE-2026-100353 (#276, three
nil-items panic paths in `openapi3filter`) sit in the absent package, and
CVE-2026-100352 (#275, NaN and Inf through the OAS 3.1 validation path) and
CVE-2026-100354 (#277, recursion on circular `allOf`, `anyOf` and `oneOf`
schemas) in the linked `openapi3` schema code, where `visitXOFOperations` is
present. Each gets its own measurement and its own decision, one at a time.

## 2026-10-21: not affected: CVE-2026-100353, the grafana server links no request decoder (#276)

*Image: grafana, inactive since 2026-10-19 and frozen at 13.1.7 (index
sha256:89c5680a868b, the digest the #256 base bump built on 2026-10-13). The
second of the five kin-openapi findings, decided on 2026-10-21, the owner's
call in chat on the evidence below, the same day as #274 and on the same
binaries: the published linux/amd64 manifest sha256:e4f626e9…, read in place
with the instrument of the entry above, `go version -m`, the pclntab read with
Go's own `debug/gosym`, `go tool nm` on the server and `strings`, extended by
one reader: the pclntab's file table, read directly with `debug/gosym` rather
than through `strings`. The script is
`triage/upstream/checks/grafana-kin-openapi-symbols.sh`, which now names the
functions of this finding and of #287 as well.*

**What the vulnerability is.** GHSA-vrcc-3ch7-hppw, CVSS 7.5 (network, low
attack complexity, no privileges, availability high), EPSS 0.34 percent (25th
percentile), not in CISA's KEV (catalogue 2026.10.16); CWE-476. The fix for
GHSA-p6wj-qrr4-pgh5 (CVE-2026-97394, 0.143.0) guarded three places where
kin-openapi's request decoder dereferences the `items` schema of an array
that OpenAPI 3.1 lets a document omit; this advisory names three it missed,
all in `openapi3filter`: a query parameter declared `type: array` without
`items`, the same inside a `deepObject` parameter, and a form-encoded body
whose array sits in an `allOf`, `anyOf` or `oneOf` sub-schema, which walks
past the guard the earlier fix put on top-level properties. The first and
third reach `(*urlValuesDecoder).parseArray`, the second `buildResObj`, both
in `openapi3filter/req_resp_decoder.go`, and both hand a nil schema to code
that dereferences it. One request from an unauthenticated client, against an
application that validates requests with `openapi3filter` against such a
document, panics the validating goroutine; under `net/http` the connection
drops, elsewhere the process. Fixed in 0.149.0 (commit 9814d1f of
2026-08-28): a nil guard in each of the two functions, six lines in one file.
Trivy names the module at v0.144.0 from the server's build info, fix version
0.149.0, on `usr/share/grafana/bin/grafana` and on no other binary.

**Where it sits, and where it does not.**

| Binary | Built with | kin-openapi | Functions (pclntab) | kin-openapi functions linked | kin-openapi files in the file table | `openapi3filter` | The seventeen named functions |
|---|---|---|---|---|---|---|---|
| `bin/grafana` (symbol table kept, 503,143 symbols) | go1.26.6 | v0.144.0 | 418,865 | 1,126 | 51 of 17,747: 50 under `openapi3/`, 1 under `routers/gorillamux/` | 0 functions, 0 symbols of any kind, 0 files, 0 strings | all absent |
| `plugins-bundled/elasticsearch/gpx_…` (v12.9.0, stripped) | go1.26.7 | none | 47,222 | 0 | 0 of 2,612 | 0 | all absent |
| `plugins-bundled/zipkin/gpx_…` (v12.4.8, stripped) | go1.26.7 | none | 36,903 | 0 | 0 of 2,087 | 0 | all absent |

The seventeen are the two fix sites, `(*urlValuesDecoder).parseArray` and
`buildResObj`; the function that dereferences,
`(*urlValuesDecoder).parseValue`; the chain that reaches them,
`(*urlValuesDecoder).DecodeArray`, `makeObject`, `decodeProperty`,
`decodeSchemaConstructs`, `UrlencodedBodyDecoder` and `MultipartBodyDecoder`;
the standalone `parseArray` and `decodeValue`; and the package's entry points
`ValidateParameter`, `ValidateRequestBody`, `ValidateRequest`,
`ValidateResponse`, `validateResponseHeader` and `RegisterBodyDecoder`. Each
is absent from every binary. The server's symbol table holds no symbol of any
kind under `kin-openapi/openapi3filter`, and its file table, the pclntab's
list of every source file the compiler emitted code from, inlined bodies
included, holds 17,747 files, of which 51 come from kin-openapi: 50 under
`openapi3/` and one under `routers/gorillamux/`, none under
`openapi3filter/`, `req_resp_decoder.go` included. The controls hold:
`openapi3.(*Schema).visitJSONArray`, the schema package's own walk over an
array value, `VisitJSON` and `Validate` are present in the server, as are its
50 `openapi3/` files; nothing of the kind appears in the plugins, which link no
kin-openapi package, as Trivy's report also says. On the file table: the entry
above read it through `strings`, whose patterns must be spelled as the table
spells a module's files, with the version in the path
(`kin-openapi@v0.144.0/openapi3/schema.go`); the direct reader counts the
same 50 and 1, and `strings` with the spelled-out path agrees.

Why the module is there is as recorded for #274: the schema validation of
alerting rules (`apps/alerting/rules/pkg/app/validation/openapi.go`,
`Schema.VisitJSON`), an `openapi2conv` build script that is not shipped, and
`routers/gorillamux` through grafana-plugin-sdk-go's experimental e2e storage
package, of which the linker kept the `init` alone. GitHub code search finds
no import of `openapi3filter` in grafana/grafana.

**What govulncheck could measure: nothing.** The Go vulnerability database
has no report for this CVE: golang/vulndb#6800, filed 2026-10-16, is open.
The pull request gate's run (Req 6.13) never fires for an inactive
definition. The symbol and file tables are the instrument, and the case is
the strong one again: an absent package.

**The rungs.** Fix: closed. The image is frozen, and no 13.1 release carries
the fix: Grafana 13.1.8 (2026-10-13) still pins kin-openapi v0.144.0, and
only `main` has moved, to v0.149.0. Avoid: nothing to drop; the schema
package is in use. Not affected: writable in the strong direction. Req 6.14
is satisfied because every named function is absent from the unstripped
server, and Req 6.15's structural basis holds: the image's entrypoint,
`bin/grafana`, never decodes a request through kin-openapi, which it does
not link. Transfer: nothing to wait for. Accept: not needed.

**Decision: not affected, vulnerable code not in the execute path, scoped to
the release** (owner's call, 2026-10-21).
`triage/vex/CVE-2026-100353.openvex.json`: product
`pkg:oci/grafana@13.1.7-alpine3.23`, subcomponent
`pkg:golang/github.com/getkin/kin-openapi`, tag-scoped for the reason given
for #274: the claim rests on what this build links, and the tag is the whole
story for a frozen image. No version-independent note.

**How it is proved.** As for #274: the gate builds nothing for an inactive
definition (Req 1.15), so the statement was proved locally before the merge,
compiled for the supported digest with its three tags and both platform
manifests (`scripts/compile-vex.sh`: seven statements compiled for grafana,
eight products of other images dropped), then `scripts/scan-image.sh` on the
pulled linux/amd64 manifest with Trivy 0.72.0 and the vulnerability database
of 2026-10-21 07:13Z. With the compiled document CVE-2026-100353 is
suppressed as `not_affected` from `grafana.openvex.json`, next to
CVE-2026-100351, and the other three kin-openapi findings stay reported; with
an empty document directory all five are reported. The first rescan after
the merge compiles it for the supported digest, re-attests the changed
document (Req 6.43), and closes #276 on evidence with the
`resolved:not_affected` grade (Req 6.53, 6.56).

**The run.** Rescan run 39770244509 (2026-10-22, 11:23Z, dispatched by the
owner on cbf4042) re-attested the document on the index and both platform
manifests and closed the issue at 11:38Z with `resolved:not_affected`, naming
the statement as the covering artifact on both manifests; the status row reads
decided (not_affected). The #301 merge had already closed the issue by itself
on 2026-10-21 at 21:20Z, through the word "closes" before the issue number in
the pull request description, a GitHub closing keyword that pre-empts the
rescan; the issue was reopened by hand on 2026-10-22 at 11:21Z, before the
run, so that the close carries the evidence and the graded label (Req 6.53,
6.56).

**The other three.** CVE-2026-100349 (#287) names `decodeValue`,
`validateResponseHeader` and `ValidateResponse`, three of the seventeen
counted above, in the same absent package: its measurement is this one, its
decision is still its own. CVE-2026-100352 (#275) and CVE-2026-100354 (#277)
sit in the linked `openapi3` schema code, where `visitXOFOperations` and
`visitJSONArray` are present, and each needs a finer read.

## 2026-10-21: not affected: CVE-2026-100349, the grafana server links no response validator (#287)

*Image: grafana, inactive since 2026-10-19 and frozen at 13.1.7 (index
sha256:89c5680a868b, the digest the #256 base bump built on 2026-10-13). The
third of the five kin-openapi findings, decided on 2026-10-21, the owner's
call in chat on the evidence below, the same day as #274 and #276 and on the
same binaries: the published linux/amd64 manifest sha256:e4f626e9…, read in
place with the instrument of the two entries above, `go version -m`, the
pclntab's function table and file table read with Go's own `debug/gosym`,
`go tool nm` on the server and `strings`, re-run for this entry rather than
quoted from the entry above. The script is
`triage/upstream/checks/grafana-kin-openapi-symbols.sh`, which has named this
finding's three functions since the entry above and now reads its source
file as well.*

**What the vulnerability is.** GHSA-74vm-87hj-r66f, CVSS 4.0 8.2 (network,
low attack complexity, attack requirements present, no privileges, no user
interaction, availability high; the advisory carries no 3.1 score), EPSS
0.37 percent (30th percentile), not in CISA's KEV (the rescan's check of
2026-10-18); CWE-476. An OpenAPI document may declare a response header with
`content` instead of `schema`, and `openapi3` accepts such a document as
valid. When `openapi3filter.ValidateResponse` validates a response of that
operation, `validateResponseHeader` hands the header's nil schema to
`decodeValue` in `openapi3filter/req_resp_decoder.go`, which dereferences
it. The response need not carry the header: declaring it is enough, so every
validated response of that operation panics the validating goroutine, under
`net/http` the connection, elsewhere the process. The document is the
trigger, not a request, which is why the advisory scores attack requirements
as present: an application validating responses against a document it did
not write crosses a trust boundary, one validating its own crashes on the
first call of the route. The same class as GHSA-jpcw-4wr7-c3vq, which
covered the request-parameter side in 0.144.0. Fixed in 0.146.0 (commit
f5441d67 of 2026-08-03, released the same day): a four-line nil guard at
the top of `decodeValue`. Trivy names the module at v0.144.0 from the
server's build info, fix version 0.146.0, on `usr/share/grafana/bin/grafana`
and on no other binary.

**Where it sits, and where it does not.** The panic path is three functions
of `openapi3filter`: `ValidateResponse`, `validateResponseHeader` and
`decodeValue`, the first two in `validate_response.go`, the third in
`req_resp_decoder.go`. All three are among the seventeen the entry above
counted; the measurement was re-run for this entry, with the two source
files read from the file table as well.

| Binary | Built with | kin-openapi | Functions (pclntab) | kin-openapi functions linked | kin-openapi files in the file table | `openapi3filter` | `ValidateResponse`, `validateResponseHeader`, `decodeValue` | `validate_response.go`, `req_resp_decoder.go` |
|---|---|---|---|---|---|---|---|---|
| `bin/grafana` (symbol table kept, 503,143 symbols) | go1.26.6 | v0.144.0 | 418,865 | 1,126 | 51 of 17,747: 50 under `openapi3/`, 1 under `routers/gorillamux/` | 0 functions, 0 symbols of any kind, 0 files, 0 strings | absent | absent |
| `plugins-bundled/elasticsearch/gpx_…` (v12.9.0, stripped) | go1.26.7 | none | 47,222 | 0 | 0 of 2,612 | 0 | absent | absent |
| `plugins-bundled/zipkin/gpx_…` (v12.4.8, stripped) | go1.26.7 | none | 36,903 | 0 | 0 of 2,087 | 0 | absent | absent |

The numbers are those of the entry above, measured again: the server links
1,126 functions of kin-openapi, 1,125 of them in the `openapi3` schema
package and one, the `init`, in `routers/gorillamux`; its file table holds
51 kin-openapi files, 50 under `openapi3/` and one under
`routers/gorillamux/`, none under `openapi3filter/`; its symbol table holds
no symbol of any kind under `kin-openapi/openapi3filter`; `strings` finds
neither the package name nor either file name. The controls hold:
`openapi3.(*Schema).VisitJSON`, `visitXOFOperations`, `visitJSONArray` and
`Validate` are present in the server, as are its 50 `openapi3/` files. The
plugins link no kin-openapi package, as Trivy's report also says.

Why the module is there is as recorded for #274: the schema validation of
alerting rules (`apps/alerting/rules/pkg/app/validation/openapi.go`,
`Schema.VisitJSON`), which validates a JSON value against a schema and is
not response validation; an `openapi2conv` build script that is not
shipped; and `routers/gorillamux` through grafana-plugin-sdk-go's
experimental e2e storage package, of which the linker kept the `init`
alone. GitHub code search finds no import of `openapi3filter` in
grafana/grafana. Nothing in the image validates an HTTP response against an
OpenAPI document, its own or another's, so the document that triggers the
panic has nothing to reach.

**What govulncheck could measure: nothing.** The Go vulnerability database
has no report for this CVE: golang/vulndb#6804, filed 2026-10-16, is open,
with two change lists of 2026-10-19 and 2026-10-21 mentioning it, so a
report is in review and not yet published. The pull request gate's run
(Req 6.13) never fires for an inactive definition. The symbol and file
tables are the instrument, and the case is the strong one for the third
time: an absent package.

**The rungs.** Fix: closed. The image is frozen, and no 13.1 release carries
the fix: Grafana 13.1.8 (2026-10-13) still pins kin-openapi v0.144.0, no
13.1 release has followed it, and only `main` has moved, to v0.149.0. Avoid:
nothing to drop; the schema package is in use. Not affected: writable in the
strong direction. Req 6.14 is satisfied because every named function is
absent from the unstripped server, and Req 6.15's structural basis holds:
the image's entrypoint, `bin/grafana`, never validates a response through
kin-openapi, which it does not link. Transfer: nothing to wait for. Accept:
not needed.

**Decision: not affected, vulnerable code not in the execute path, scoped to
the release** (owner's call, 2026-10-21).
`triage/vex/CVE-2026-100349.openvex.json`: product
`pkg:oci/grafana@13.1.7-alpine3.23`, subcomponent
`pkg:golang/github.com/getkin/kin-openapi`, tag-scoped for the reason given
for #274: the claim rests on what this build links, and the tag is the whole
story for a frozen image. No version-independent note.

**How it is proved.** As for #274 and #276: the gate builds nothing for an
inactive definition (Req 1.15), so the statement was proved locally before
the merge, compiled for the supported digest with its three tags and both
platform manifests (`scripts/compile-vex.sh`: eight statements compiled for
grafana, eight products of other images dropped), then
`scripts/scan-image.sh` on the pulled linux/amd64 manifest with Trivy 0.72.0
and the vulnerability database of 2026-10-21 07:13Z. With the compiled
document CVE-2026-100349 is suppressed as `not_affected` from
`grafana.openvex.json`, next to CVE-2026-100351 and CVE-2026-100353, and the
two remaining kin-openapi findings stay reported; with an empty document
directory all five are reported. The first rescan after the merge compiles
it for the supported digest, re-attests the changed document (Req 6.43), and
closes #287 on evidence with the `resolved:not_affected` grade (Req 6.53,
6.56).

**The run.** Rescan run 39770244509 (2026-10-22, 11:23Z, dispatched by the
owner on cbf4042) re-attested the document on the index and both platform
manifests and closed the issue at 11:38Z with `resolved:not_affected`, naming
the statement as the covering artifact on both manifests; the status row reads
decided (not_affected). The #302 merge had already closed the issue by itself
at 07:45Z the same day, through the word "closes" before the issue number in
the pull request description, a GitHub closing keyword that pre-empts the
rescan; the issue was reopened by hand at 11:21Z, before the run, so that the
close carries the evidence and the graded label (Req 6.53, 6.56).

**The other two.** CVE-2026-100352 (#275) and CVE-2026-100354 (#277) sit in
the linked `openapi3` schema code, where `visitXOFOperations` and
`visitJSONArray` are present, and each needs a finer read than an absent
package allows.

## 2026-10-23: not affected: CVE-2026-100352, the grafana server never selects kin-openapi's JSON Schema 2020-12 validator (#275)

*Image: grafana, inactive since 2026-10-19 and frozen at 13.1.7 (index
sha256:89c5680a868b, the digest the #256 base bump built on 2026-10-13). The
fourth of the five kin-openapi findings and the first that sits in code the
server does link, the `openapi3` schema package the three entries of
2026-10-21 counted at 1,125 functions. The evidence pass is of 2026-10-22,
the owner's call in chat on it, recorded here on 2026-10-23 together with
#277 below, one pull request for both. The binaries are the ones of the
entries above, the published linux/amd64 manifest sha256:e4f626e9…, read in
place: `go version -m`, the pclntab readers and `go tool nm` of
`triage/upstream/checks/grafana-kin-openapi-symbols.sh`, which now names this
finding's functions and files and the jsonschema module, and a new
instrument, a disassembly of the whole server binary with `go tool objdump`
that lists every direct call into kin-openapi and into the validator it
hands values to: `triage/upstream/checks/grafana-kin-openapi-callers.sh`.*

**What the vulnerability is.** GHSA-rj39-cv6w-8wv7, CVSS 3.1 7.5 (network,
low complexity, no privileges, no user interaction, availability high), EPSS
0.43 percent (36th percentile), not in CISA's KEV (the rescan's check of
2026-10-22); CWE-754. kin-openapi's built-in schema visitor, `visitJSON`,
refuses a NaN or infinite float before it compares anything
(`ErrSchemaInputNaN`, `ErrSchemaInputInf`, `openapi3/schema.go:1960`). Its
JSON Schema 2020-12 path does not: when `Schema.VisitJSON` is called with the
`EnableJSONSchema2020()` option, the option the library documents for
OpenAPI 3.1 documents, it dispatches to `useJSONSchema2020`
(`schema.go:1945`), which builds a validator from
`santhosh-tekuri/jsonschema/v6` and hands the value straight through
(`schema_jsonschema_validator.go:204`). In jsonschema v6.0.2, `numValidate`
turns the number into a `*big.Rat` by parsing its printed form; for NaN and
Inf the parse fails silently and returns nil, which `Rat.Cmp` dereferences.
The advisory's delivery is a YAML request body (`.nan`, `.inf`, `-.inf`,
which `openapi3filter.YamlBodyDecoder` turns into the Go values) validated
against a 3.1 document with a numeric constraint; the panic takes the
validating goroutine, under `net/http` the connection. Fixed in 0.148.0
(commit 4487f198 of 2026-08-27, released the same day) by bumping
jsonschema to v6.0.3, which guards the parse. Trivy names the module at
v0.144.0 from the server's build info, fix version 0.148.0, on
`usr/share/grafana/bin/grafana` and on no other binary.

**Where it sits.** Unlike the three findings above, the functions are in
the binary: `useJSONSchema2020`, `newJSONSchemaValidator`,
`(*jsonSchemaValidator).validate` and jsonschema's `numValidate` are present
(one symbol each in `go tool nm`), and so is jsonschema/v6 v6.0.2 itself
(284 functions, 383 symbols). Presence is not reachability, and Req 6.14
speaks of a reachable symbol; the measurement for this entry is who calls
them. `go tool objdump` on the whole server (418,865 functions in the
pclntab; every call the linker resolved by name, 33 sites among the named
functions) gives the call graph below; `go tool nm` adds the closures, which
a disassembly cannot attribute because an option is passed as a function
value.

| Measured on `bin/grafana` | Result |
|---|---|
| Direct calls into kin-openapi from outside the module | 2: `grafana-app-sdk/app.(*VersionSchema).AsOpenAPI3` to `openapi3.(*Loader).LoadFromData`; `grafana/apps/alerting/rules/pkg/app/validation.(*SpecValidator).ValidateOpenAPISpec` to `openapi3.(*Schema).VisitJSON` |
| Direct calls into jsonschema/v6 from outside jsonschema and kin-openapi | 0 |
| Callers of `useJSONSchema2020` | 1, `VisitJSON`, under the setting |
| Callers of `newJSONSchemaValidator` and of `(*jsonSchemaValidator).validate` | 1 each, `useJSONSchema2020` |
| Callers of jsonschema's `numValidate` | 1, jsonschema's own `(*validator).validate` |
| Callers of `validateExampleValue` | 3, all in kin-openapi: `(*MediaType).Validate`, `(*Parameter).Validate`, `(*Schema).validate` |
| Callers of `(*T).Validate`, the spec-time entry point | 0 |
| Closures that can set the 2020-12 setting (`EnableJSONSchema2020`, named after the caller it was inlined into) | 1: `validateExampleValue.EnableJSONSchema2020.func4` |
| Option closures handed to `VisitJSON` by callers outside kin-openapi | 1: `ValidateOpenAPISpec.MultiErrors.func1` |
| Method values taken of any `openapi3` `Validate` method (`-fm` wrappers) | 0 |
| `openapi3filter`, `YamlBodyDecoder` | 0 symbols (the entries above) |

**What the calls mean.** The two entry points are the whole of grafana's
use of kin-openapi. The first loads grafana's own kind schema at app start:
`AsOpenAPI3` (grafana-app-sdk v0.56.2, `app/manifest.go:693-711`) wraps the
generated schemas in a document declared `openapi: 3.0.0` and hands it to
`LoadFromData`, which parses and resolves references and validates nothing;
no function in the binary calls `(*T).Validate`. The second runs on every
create and update of an alerting rule, recording rule and rule sequence
(`validation/builder.go:50-58` and `app.go:76-94` at v13.1.7; the app
installs whenever unified alerting is on, `register.go:56`):
`ValidateOpenAPISpec` (`validation/openapi.go:38-50`) marshals the typed
spec with `encoding/json`, decodes it back into `any`, and calls
`VisitJSON(decoded, openapi3.MultiErrors())`. That option list is the
measurement. `VisitJSON` takes the 2020-12 path only when
`settings.useJSONSchema2020` is true (`schema.go:1945`); the field is set
only by the closure `EnableJSONSchema2020` returns
(`schema_validation_settings.go:158-160`); the symbol table holds one copy
of that closure in the whole binary, the one the compiler inlined into
kin-openapi's own `validateExampleValue` (`example_validation.go:15-16`),
which validates a document's examples under `(*T).Validate`, which nothing
calls; and the grafana caller's only option closure is `MultiErrors`. So
every value the server ever validates goes through `visitJSON`, the visitor
with the guard, and the validator that panics is never constructed. Source
agrees with the binary: at v0.144.0 the option is passed in four places,
example validation and three sites in `openapi3filter`'s request and
response validators (`validate_request.go:248` and `:360`,
`validate_response.go:77`), the package the entries above showed absent.

**The second wall.** The guarded visitor never sees the values the advisory
needs either. A rule arrives as JSON through the Kubernetes-style API (the
binary holds no YAML body decoder), is decoded into the typed spec, and is
marshalled and decoded once more before the visit. `encoding/json` refuses
NaN and both infinities on the way out (`json: unsupported value: NaN`) and
refuses the literals and an overflowing number on the way in (`cannot
unmarshal number 1e400 into Go value of type float64`), measured with a
four-line program on go1.25.7. The numeric constraints that would make the
2020-12 validator compare at all exist in two places of the generated
schemas, AlertRule's `PanelRef.panelID` (`minimum: 0`, exclusive) and
`spec.missingSeriesEvalsToResolve` (`minimum: 0`), and neither can be handed
a NaN.

**What govulncheck could measure: nothing.** The Go vulnerability database
has no report for this CVE: golang/vulndb#6795, filed 2026-10-15, is open.
The pull request gate's run (Req 6.13) never fires for an inactive
definition. The disassembly and the symbol table are the instrument, and the
basis is structural (Req 6.15): the image's entrypoint, `bin/grafana`,
constructs the JSON Schema 2020-12 validator in no code path it starts.

**The rungs.** Fix: closed. The image is frozen, and no 13.1 release carries
the fix: Grafana 13.1.8 (2026-10-13) still pins kin-openapi v0.144.0, no
13.1 release has followed it, and only `main` has moved, to v0.149.0. Avoid:
nothing to drop; the schema package is in use. Not affected: writable. Req
6.14 is satisfied because govulncheck reports no symbol for this CVE,
reachable or not, and the structural basis of Req 6.15 is the one stated.
Transfer: nothing to wait for. Accept: not needed.

**Decision: not affected, vulnerable code not in the execute path, scoped to
the release** (owner's call in chat on the evidence pass of 2026-10-22).
`triage/vex/CVE-2026-100352.openvex.json`: product
`pkg:oci/grafana@13.1.7-alpine3.23`, subcomponent
`pkg:golang/github.com/getkin/kin-openapi`, tag-scoped for the reason given
for #274: the claim rests on what this build links and calls, and the tag is
the whole story for a frozen image. No version-independent note: a future
Grafana may validate a 3.1 document with examples, and no future Grafana
will be built here.

**How it is proved.** As for the three entries above: the gate builds
nothing for an inactive definition (Req 1.15), so the statement was proved
locally before the merge, compiled for the supported digest with its three
tags and both platform manifests (`scripts/compile-vex.sh`: ten statements
compiled for grafana, eight products of other images dropped), then
`scripts/scan-image.sh` on the pulled linux/amd64 manifest with Trivy 0.72.0
and the vulnerability database of 2026-10-21 07:13Z. With the compiled
document all five kin-openapi findings are suppressed as `not_affected` from
`grafana.openvex.json` and one finding stays reported, CVE-2026-111943
(#300, Go's `crypto/x509`); with an empty document directory all five are
reported, eight in all. The first rescan after the merge compiles it for the
supported digest, re-attests the changed document (Req 6.43), and gives
#275 its close on evidence with the `resolved:not_affected` grade (Req 6.53,
6.56); the run is recorded here when it does.

**The run.** Rescan run 39959263177, dispatched by the owner on 2026-10-23 at
13:12Z on db23c0f, the squash of #307 and the first run carrying this
statement: the day's scheduled run (39948543838, 11:47Z) had checked out
203c230, before the merge. It attested today's reports and re-attested
grafana's document at 13:24Z (the document on the index digest, read back
from the registry at 13:40Z, carries nineteen statements with the timestamp
2026-10-23, CVE-2026-100352 among them) and closed the issue at 13:24Z with
`resolved:not_affected`, naming this statement, applied from
`grafana.openvex.json` with the justification
`vulnerable_code_not_in_execute_path`, as the covering artifact on both
platform manifests, e4f626e99435 and f26298a61be4; the status issue and the
page followed at 13:33Z, the row reading decided (not_affected), decided
2026-10-23, "not affected: vulnerable code not in execute path". No detour
this time: the squash message and the pull request description carried no
closing keyword before an issue number, and the issue stayed open from the
merge at 13:08Z until the evidence closed it (Req 6.53, 6.54).

## 2026-10-23: not affected: CVE-2026-100354, the grafana server validates only its own acyclic schema (#277)

*Image: grafana, frozen at 13.1.7 as above. The last of the five kin-openapi
findings, the same evidence pass, binaries and instruments as the entry
above, the same pull request. This one needs the finest read of the five:
the vulnerable functions are present, and they run.*

**What the vulnerability is.** GHSA-g8cf-rcjf-c8cf, CVSS 3.1 7.5 (the same
vector), EPSS 0.44 percent (37th percentile), not in CISA's KEV (the
rescan's check of 2026-10-22); CWE-674. kin-openapi's spec-time `Validate`
walks a schema with a stack and tolerates a combinator chain that refers
back to itself (`schema.go:1396`), and its loader resolves circular
references on purpose, to allow recursive data. The runtime visitor has no
such check: `visitJSON` calls `visitXOFOperations` (`schema.go:2189`), which
calls `visitJSON` on every member of `oneOf`, `anyOf` and `allOf` (five call
sites in the disassembly), and on a schema whose chain comes back to itself
the recursion is unbounded on the first value visited. In Go that is a fatal
stack overflow, not a panic: `recover` does not catch it, `net/http`'s
per-connection recovery does not help, and the process ends with every
goroutine in it. The advisory names a second site of the same shape,
`decodeValue` in `openapi3filter`'s request decoder, with `parseValue` and
`buildResObj`. Fixed in 0.149.0 (commit 9245cef6 of 2026-08-28, released
the same day): a set of visited schemas carried through `visitJSON`, and a
guarded `decodeValue`. Trivy names the module at v0.144.0, fix version
0.149.0, on `bin/grafana` alone.

**Where it sits, and what runs.** `visitJSON` and `visitXOFOperations` are
present (the controls of the three entries above); `decodeValue` and the
rest of `openapi3filter` are absent (0 functions, 0 symbols, 0 files, 0
strings, the entries of 2026-10-21). The visitor runs: `ValidateOpenAPISpec`
calls `VisitJSON` on every create and update of the three alerting kinds,
and `VisitJSON` without the 2020-12 option is `visitJSON`. What decides this
finding is not whether the function runs but what it is given. The
recursion needs a schema with a cycle; the value is only walked along it.

**Whose schema.** There is one schema, and the server builds it from itself.
The three kind schemas are generated into the binary at build time
(`apps/alerting/rules/pkg/apis/manifestdata/alerting_manifest.go` at
v13.1.7, three embedded OpenAPI component sets), and a parse of them (a walk
over the JSON, counting keys, and a depth-first search over the component
reference graph) gives:

| Kind | Components | `$ref` | `oneOf` | `allOf` | `anyOf` | `not` | Reference cycles |
|---|---|---|---|---|---|---|---|
| AlertRule | 20 | 26 | 1 (`NotificationSettings`: `SimplifiedRouting` or `NamedRoutingTree`, no discriminator) | 0 | 0 | 1 (a pattern under `PromDuration`) | none |
| RecordingRule | 13 | 14 | 0 | 0 | 0 | 1 (the same) | none |
| RuleSequence | 8 | 8 | 0 | 0 | 0 | 1 (the same) | none |

The visitor never sees even these as written. `NewSpecValidator`
(`validation/openapi.go:23-36`) takes the kind's `spec` schema from
`AsCRDOpenAPI3`, which loads the document (`AsOpenAPI3`, the entry above)
and rebuilds the kind's schema with `GetCRDOpenAPISchema` and
`resolveSchema` (grafana-app-sdk v0.56.2, `app/manifest.go:1069-1320`):
every `$ref` is replaced by a fresh copy of the referenced schema, with a
visited set per branch, and a reference met again on the same branch becomes
`{type: object, x-kubernetes-preserve-unknown-fields: true}` (lines
1109-1115); properties, items and additional properties are resolved the
same way into new nodes; and the combinators are rewritten for Kubernetes'
structural schemas, each `allOf` and `anyOf` member into a leaf of required
fields while its fields merge into the parent (1236-1251, 1306-1320), each
`oneOf` member into a leaf of required fields with a `not` of `anyOf`
required leaves excluding the other branches, or the `oneOf` cleared when no
branch has required fields (1255-1300). The output is a tree built by a
terminating recursion out of new nodes: no node points back to an ancestor,
and no combinator member is anything but a leaf. The visitor is handed
`crd.Properties["spec"]` of that tree, once, for the life of the process.

**What a client controls.** The value: a rule's `spec`, as JSON through the
Kubernetes-style API, marshalled and decoded again before the visit (the
entry above). `VisitJSON` takes the value as data and the schema as its
receiver; no field of the value selects, loads or alters a schema (the one
`oneOf` has no discriminator, so `resolveDiscriminatorRef` reads nothing
from the value, `schema.go:2149-2152`). A request can make the visitor
reject a rule; it cannot make the visitor recurse through a chain the server
did not build, and the only recursion the generated schemas allow is the
data's own (an `ExpressionMap` of `Expression`s, arrays of
`TimeIntervalRef`), which the JSON decoder bounds first. No other code in
the binary gives kin-openapi a schema: the two entry points of the table
above are all there is, and nothing links the request decoder.

**What govulncheck could measure: nothing.** golang/vulndb#6785, filed
2026-10-15, is open, so there is no report; the gate never runs for an
inactive definition.

**The rungs.** Fix: closed, as above (13.1.8 pins v0.144.0; v0.149.0 is on
`main` only). Avoid: the schema validation of rules is the feature; nothing
to drop. Not affected: writable, but not in the direction of the entries
above. The vulnerable code is in the execute path, it runs on every rule
write, so `vulnerable_code_not_in_execute_path` would be false, and Req 6.14
and 6.15 do not apply. OpenVEX's
`vulnerable_code_cannot_be_controlled_by_adversary` says what the evidence
says: the input that triggers the flaw is the schema, the schema is the
server's own, built from a generated document by a resolver that produces an
acyclic tree, and no request reaches it. The first use of this justification
in the repo; the rescan's status renderer prints any justification as words
(`triage/rescan/decision.go:92`), so the status row reads "not affected:
vulnerable code cannot be controlled by adversary", and Trivy applied the
statement in the local proof below. Transfer: nothing to wait for. Accept:
not needed.

**Decision: not affected, vulnerable code cannot be controlled by an
adversary, scoped to the release** (owner's call in chat on the evidence
pass of 2026-10-22). `triage/vex/CVE-2026-100354.openvex.json`: product
`pkg:oci/grafana@13.1.7-alpine3.23`, subcomponent
`pkg:golang/github.com/getkin/kin-openapi`, tag-scoped: the claim rests on
the schemas this build generates and the resolver and callers this build
links. No version-independent note: a future Grafana may hand kin-openapi a
schema from elsewhere, and no future Grafana will be built here.

**How it is proved.** The same local run as the entry above (ten statements
compiled, Trivy 0.72.0, the database of 2026-10-21 07:13Z): with the
compiled document CVE-2026-100354 is suppressed as `not_affected` with this
justification, next to the four others, and CVE-2026-111943 alone stays
reported; with an empty document directory all five are reported. The first
rescan after the merge re-attests the changed document and gives #277 its
close on evidence with the `resolved:not_affected` grade (Req 6.43, 6.53,
6.56); the run is recorded here when it does. With it the five kin-openapi findings of
the frozen image are decided, and #300 is the image's last open finding.

**The run.** The same run, 39959263177 (2026-10-23, 13:12Z, dispatched by the
owner on db23c0f after the day's scheduled run had checked out 203c230),
re-attested the document at 13:24Z with this statement in it (nineteen
statements, timestamp 2026-10-23, read back from the index digest at 13:40Z)
and closed the issue at 13:24Z with `resolved:not_affected`, naming the
statement, applied from `grafana.openvex.json` with the justification
`vulnerable_code_cannot_be_controlled_by_adversary`, as the covering
artifact on both platform manifests. The closing comment quotes the
justification as written; the status row of 13:33Z renders it as words,
"not affected: vulnerable code cannot be controlled by adversary", the
generic rendering noted above, so the first use of this justification
reached the published status without a code change. With it the five
kin-openapi findings of the frozen image are closed on evidence: #274, #276
and #287 by run 39770244509 on 2026-10-22, #275 and #277 by this run.

## 2026-10-23: the KEV feed outage drill, both arms fail closed by name (task 16.8)

*Image: drill-app. Task 16.8, conductor track `kev-drill-input_20261023`:
#308 amended Req 7.7 and 7.10 so that a dispatch input is a declared value
the policy lint holds, #310 added the `drill` input to `rescan.yml`'s
dispatch with its substitutes under `triage.drills` in
`catalogue-policy.yaml`. Both arms fetch CISA's KEV catalogue before
evaluating the exception tiers and fail closed when the fetch fails (Req
6.59, 6.60); neither outage branch had run live (ledger rows 6.59 and 6.60,
status `drill 16.8`). The drill induces the outage without a second code
path: the declared `kev-outage` address,
`https://kev-feed.invalid/known_exploited_vulnerabilities.json`, under a
top-level domain RFC 2606 reserves so that no resolver answers, substituted
for the feed, on the gate by a branch and on the rescan by the input.*

**Why an address under `.invalid`.** The outage has to be certain and
harmless: `curl` fails at name resolution (exit 6, could not resolve host)
before any connection, every time, on every runner, with nothing reached;
the error line each arm prints carries the address, so a resolver that
answered would show as a fetch that succeeded. The alternative, a reachable
address serving an error, exercises the same `curl -f` branch but depends
on a server.

**The gate's half (2026-10-23, 20:45 to 20:51Z).** A pull request carries
no dispatch inputs, so the gate's half is a branch: drill #313, a draft
never merged, commit 1b221d8 on 9e62294, sets `triage.kev_feed` to that
address and adds one comment line to `image/drill-app/image.yaml`, the
smallest change that puts drill-app in the build matrix (the matrix
derives from changed paths under `image/`, so the policy edit alone builds
nothing; the active-set lint admits a change to an active definition).
Build run 40021724071: the affected-definitions job named drill-app; the
matrix job built the image (20:49:01Z), gave it a local identity, scanned
it (Trivy, 20:49:11Z) and ran the portability and reachability steps as on
every drill-app pull request; then step 19, `exception tiers against KEV
(Req 6.50)`, read the policy file's feed through `scripts/triage-policy.sh
. kev-feed` and failed in one second (20:50:48Z to 20:50:49Z) with
`drill-app: the CISA KEV feed
(https://kev-feed.invalid/known_exploited_vulnerabilities.json) is
unavailable, so the exception tiers cannot be evaluated; this pull request
fails closed (Req 6.59)`. Behind it the scan gate and every release step
were skipped (only the scan-report upload, which runs regardless, ran), and
the build gate went red at 20:51:05Z (job 120647720657): the tiers were not
evaluated against an empty KEV set, which would have handed every exploited
finding the widest tier. Validate run 40021724024 green, the fourteen lints
over the drilled state; e2e run 40021724069 with nothing to test; the chart
run 40021724130 green. The owner's update of the branch with main at
20:46:07Z (merge commit 8127bd0, the branch's tip since) ran the gate a
second time: build run 40021765400 red at the same step at 20:51:14Z (job
120647848842) with the same line, the build gate red at 20:51:31Z;
validate run 40021765479, e2e run 40021765460 and chart run 40021765405
green. Rehearsed in the worktree before the push with the
step's shell verbatim: `curl: (6) Could not resolve host: kev-feed.invalid`,
the same line, exit 1. Ledger row 6.59 flips to exercised on this.

**The rescan's half (2026-10-23, 21:04 to 21:24Z).** The owner dispatched
`rescan.yml` on main (2f53e31) with `drill: kev-outage` at 21:04:35Z, after
the day's scheduled run (39948543838, 11:47Z) and the 13:12Z dispatch
(39959263177, the close on evidence of #275 and #277): run 40024066594, job
120655680352. Up to the invariants step the run did what every dispatch
does: enumerated the catalogue, scanned every platform manifest (21:07:50Z),
read the lifecycle's evidence and decided on it, attested today's reports
with replace (21:08:11Z to 21:17:40Z, the day's reports replaced by the
day's reports) and applied the lifecycle on the attested evidence
(21:17:42Z; #300, the one open cve issue, untouched). Then the invariants
step (21:19:07Z) read the substitute through `scripts/triage-policy.sh .
drill-feed kev-outage`, annotated `drill kev-outage: the KEV feed is
substituted with https://kev-feed.invalid/known_exploited_vulnerabilities.json
for this run only (task 16.8); the scheduled run reads the declared feed`,
fetched it through the same `curl` the declared feed goes through and
failed with `the substituted KEV feed (drill kev-outage)
(https://kev-feed.invalid/known_exploited_vulnerabilities.json) is
unavailable: the exception tiers were not evaluated today, which is a
failure of this run, not a pass (Req 6.60)`; the
step's other checks passed in the same step, its log (read by the owner on
the run page; the API exposes the annotations only) showing
`check-visibility: 7 repositories and 47 tags all answer an unauthenticated
request (Req 2.21)` and `verify-catalogue: 26 admitted, control rejected;
the admission policy holds over every tag-referenced digest (Req 2.24)`
before the warning, the fetch's own `curl: (6) Could not resolve host:
kev-feed.invalid` between the warning and the error line, and
`check-attestation-count: every one of 75 tag-referenced digest(s) and
platform manifest(s) carries exactly one OpenVEX attestation` and
`revocations: 0 recorded, 0 referenced by a catalogue tag` after it, exit 1
after one minute and twenty-five seconds. The authenticity, portability, smoke-test and expiry steps
ran under `always()` (21:19:16Z to 21:23:59Z). The refusals by name: the
enrich step (21:23:59Z), `enrich: no KEV catalogue on disk (the invariants
step reports why); today's issue set and status are not built (Req 6.60)`
(the step's log, read by the owner, shows `DRILL: kev-outage` in its env),
behind it the dedup, the issue set, the Grype second opinion and the
new-CVE filing skipped; the status step (21:24:00Z), `catalogue status:
/home/runner/work/dhc-pipeline/dhc-pipeline/rescan-out/kev.json is missing
(the step that produces it reports why); no status published today (Req
6.46, 6.47)`, behind it the status publish, the status upload and the page
upload skipped, and the page job skipped for want of a generation date.
The posture invariants, the summary and the artifact upload ran; the
summary's first line is the workflow's `- drill: kev-outage (the KEV feed
substituted with https://kev-feed.invalid/known_exploited_vulnerabilities.json,
this run only; task 16.8)` (the job summary is not readable through the API
from the devcontainer; the warning annotation above carries the same input
and address). The status issue (#151) kept its 13:33Z body and the page its
13:33Z data. The run red by the invariants step and by each refusal, as Req
6.60 asks: a feed outage is a non-evaluation, never an evaluation against an
empty KEV set. Ledger row 6.60 flips to exercised on this.

**The recovery (2026-10-24, 11:12 to 11:30Z).** The next scheduled run,
40088952931 on main at ec0692e, carried no input, so `DRILL` fell back to
`none` (the workflow's `inputs.drill || 'none'`): the invariants step read
the declared feed and passed (11:21:32Z to 11:23:05Z, no drill annotation
on the job), the enrich step ran (11:29:20Z), the issue set was built with
nothing new to file (the Grype second opinion and the filing step skipped;
#300 the one open cve issue, untouched), the status was published to #151
at 11:29:24Z (`generated: 2026-10-24`, 42 findings, 1 undecided within its
ceiling, 12 decided, 29 fixed), the status data and the page were uploaded,
and the page job deployed the page at 11:29:47Z with its check that the
served data is this run's (Req 6.62) green. The summary's drill line on a
schedule event is the workflow's `- drill: none` (the summary is not
readable through the API from the devcontainer; the absence of the
substitution's warning annotation on the job says the same). The status
issue and the page carried the 13:33Z data of 2026-10-23 until 11:29Z, as
the task text and the track's risk table say. Task 16.8 is done on these
runs; 16.3, the KEV-listed finding under an exception, is next, and its
drill reads the `kev-synthetic` value this track shipped.

**What the drill found.** Both arms fail closed by name on an unreachable feed: the gate's tier step stopped in one second and every release step behind it was skipped (Req 6.59); the rescan's invariants step failed the run, the enrich and status steps refused, each naming the step that reports why (Req 6.60), and the status issue and the page kept their 13:33Z data until the next scheduled run. An outage is a non-evaluation, never an evaluation against an empty KEV set, which would hand every exploited finding the widest tier. The dispatch attested the day's reports and applied the lifecycle before the fetch. An address under `.invalid` makes the outage certain and harmless. Ledger rows 6.59 and 6.60 are exercised; the job summary is not readable through the API from the devcontainer, the warning annotation carrying the same input and address.

## 2026-10-25: the drill's HIGH listed as exploited by the synthetic feed, the standing exception refused in both arms, re-decided to one day (task 16.3)

*Image: drill-app. Task 16.3, conductor track `kev-ceiling_20261024` (#318,
squash a764a23). Every exception's span, decision date to expiry, is held to
a tier: the severity's ceiling (90 days for a HIGH, 30 for a CRITICAL), or
14 days once CISA lists the finding as exploited (`triage.kev_ceiling`;
Req 6.50 on the gate, 6.51 on the rescan). Neither refusal had run live
(ledger rows 6.50 and 6.51, status `drill 16.3`): no exception had exceeded
its tier in any run. The drill's object is the standing exception on
CVE-2025-30204 (golang-jwt `ParseUnverified`, decided 2026-10-18, expiring
2027-01-16: 90 days, the HIGH tier in full). CISA does not list that CVE, so
the drill reads the `kev-synthetic` feed task 16.8 shipped,
`triage/drills/kev-synthetic.json`, one entry naming it: the case of a list
that grew after the decision was made. Nothing in the code changed, and no
exception was written over its tier.*

**The rescan's half (2026-10-25, 11:13 to 11:31Z).** The owner
dispatched `rescan.yml` on main at a764a23 with `drill: kev-synthetic` (run
40187973579, job 121152713348) at 11:13:41Z, before the day's scheduled run,
which had not started by then, nor by the time this was written (11:33Z). As on every dispatch, the run
attested the day's reports and re-attested the OpenVEX documents where they
changed (register row M17). The invariants step fetched the synthetic feed
in place of CISA's, the warning annotation naming the substitution, and
failed at 11:24:49Z (step 14) with `check-exceptions:
triage/accepted-risk/drill-app.yaml: CVE-2025-30204 runs 90 days from
2026-10-18 to 2027-01-16, over its 14-day ceiling (listed in CISA KEV)` and
`check-exceptions: 1 exception(s) over their tier across 11 checked (Req
6.50/6.51)`, every unexpired exception of the catalogue evaluated: the
standing exception, 76 days over the KEV tier, refused by name as a failure
of the run (Req 6.51). The KEV set stayed on disk, so the
steps behind it ran: the enrich step (11:30:32Z), the issue set with nothing to file (the filing step skipped), the status published to
#151 at 11:30:36Z with CVE-2025-30204's KEV column reading yes for the
first time (Req 6.46), the page deployed at 11:31:01Z. The status and
the page read yes on a drill definition until the next scheduled run reads
CISA's feed again.

**The gate's half (2026-10-25, 11:15 to 11:20Z).** Pull request #319's first
commit (ee48046) pointed `triage.kev_feed` at the synthetic feed's address
and put drill-app in the build matrix with one comment line, the shape of
#313 (task 16.8). Build run 40188092683 built and scanned drill-app as on
any drill-app pull request (the Trivy scan green at 11:18:29Z), then step 19
`exception tiers against KEV (Req 6.50)` failed at 11:20:15Z (job
121153084106) with the same breach line and `1 exception(s) over their tier across 2
checked`, the one image's file, the build gate red at 11:20:30Z;
validate run 40188092562, the render gate and the e2e gate green. Both
lines leave with the second commit; neither merges.

### RE-DECIDED: the drill's HIGH against the KEV ceiling, one day

The finding, the module and the reachability are those of 2026-10-18, and
so is the treatment: accept, for the reasons argued there (the finding is
the drill's reason to exist, its removal is drill 16.6, not_affected is
forbidden by govulncheck's reach into `ParseUnverified`, transfer has no
owner but the owner). What changes is the clock: under a feed that lists
the CVE, the entry's span must sit within the 14-day KEV tier, and the
standing 90 days do not.

**Decision: accept, re-decided** (owner's call, 2026-10-25; `decided_at`
2026-10-25, `expired_at` 2026-10-26: one day). The owner's call of
2026-10-24 was a short expiry with no waiting on an arbitrary timeline; of
2026-10-25, shorter than the four days task 16.4's text had drafted. One
day, not zero: Trivy drops an ignore entry once its `expired_at`, read as
midnight UTC of that date, is before now (`pkg/result/ignore.go`, `Prune`,
the same line in the pinned 0.75.0), while `lint-accepted-risk.sh` and
`compile-vex.sh` keep an entry live through its expiry day; with zero days
the pass dispatch of this drill would also have counted the finding again.
The lint passes with its one warning, `expires in 1 days (2026-10-26)`.

**Exit condition:** the lapse is intended. From 00:00 UTC on 2026-10-26
Trivy counts the finding again; from 2026-10-27 the compiler can name the
lapse in an `under_investigation` statement with the first-seen time
carried; drill 16.4 observes both days, its track opened today. Drill 16.6
fixes the finding. The pass of this re-decided entry against the synthetic
feed, on a second dispatch after this merges, is recorded below once
observed, never predicted.

**Merged, 2026-10-25 11:55:37Z** (#319, squash 714614f): the re-decided
entry, the LOG entry above, the ledger rows; neither drill line. The second
commit's build had named drill-app again, by design: `build.yml` rebuilds the
image a changed exception file names so that the gate re-runs against the
exception (run 40189524943, green: the Trivy scan, govulncheck, the tier step
against CISA's feed and the scan gate), which the track's plan had not
expected; main's push build reads image paths alone and built nothing.

**Between the two dispatches (11:42 to 11:58Z).** The day's scheduled run,
40189980851, started at 11:42:20Z on a764a23, before the merge, so it read
the standing entry and CISA's feed: the invariants step green at 11:51:28Z
with nothing to report, no expiry warning, the status published to #151 at
11:57:19Z with CVE-2025-30204's KEV column back to no, the page at
11:57:43Z. The first run to read the re-decided entry on the declared feed is
the scheduled run of 2026-10-26, drill 16.4's.

**The pass (2026-10-25, 11:59 to 12:15Z).** The owner's second dispatch
with `drill: kev-synthetic` (run 40191153604, main at 714614f, job
121162258991): the invariants step evaluated the re-decided entry against the
synthetic feed and passed at 12:08:34Z, `check-exceptions: ok drill-app
CVE-2025-30204: 1 days within the 14-day ceiling (listed in CISA KEV)`
being the line the step prints on a pass, the step green with no breach annotation; the expiries step warned `CVE-2025-30204 expires in 1 days
(2026-10-26)` (the warning annotation on `triage/accepted-risk/drill-app.yaml` at 12:14:20Z), 16.4's first observation; the status published
to #151 at 12:14:23Z with KEV yes once more and "accepted risk until
2026-10-26"; the page at 12:14:46Z; the run green. Task 16.3 is done on
these runs: both arms refused the standing exception by name on the feed
that listed the finding, and passed the re-decided one. Drill 16.4 follows
from midnight UTC.

**What the drill found.** The tier check holds on both arms: under a feed that lists the finding, the rescan refused the standing 90-day exception by name, 76 days over the 14-day KEV tier (Req 6.51), and the gate refused the same entry (Req 6.50); the re-decided one-day entry passed the rescan's step against the synthetic feed. With the KEV set on disk, the steps behind the failed step ran, and the status and the page read KEV yes for the first time (Req 6.46) until the scheduled run read CISA's feed again. One day, not zero, follows from the two clocks: Trivy drops an entry from midnight UTC of its expiry day, the lint and the compiler keep it live through that day. Unplanned: a changed exception file puts its image in the build matrix, so the gate re-ran against the entry.

## 2026-10-26: deliberate violations, every lint refuses by name (task 16.15)

*Task 16.15, conductor track `deliberate-violations_20261025` (#322, squash
c1c8aa6, the owner's call of 2026-10-25). Fifteen conventions of this
repository were held by lints and gates that had refused nothing live;
their ledger rows read `drill 16.15`. The drill pull request #323, a draft
from its opening and never merged, supplied the violations one per commit,
each commit undoing the previous one so that each run refused one thing and
named it; every refusal below was read from the commit's own check runs and
annotations, by its sha. Nothing in the code changed.*

**The first pass, and the nine commits done again.** Twenty-one commits
went up between 13:23 and 13:37Z. Commit 10 added `.trivyignore.yaml` and
the drill's own reset script, which checked the base's files out and
cleaned untracked ones, never removed a file the base lacked: commits 11 to
21 all carried the ignore file, and since the accepted-risk lint runs early
in the validate job, which stops at its first failing step, commits 13 to 17
were refused for the stray file and not for their own violation, while 18
to 21 were refused twice. Commits 13 to 21 were pushed again with the script
corrected, between 13:45 and 13:51Z, each carrying its one violation; the
first attempt's commits stay on the branch. Thirty commits in all.

**What else was red.** The expiry of the drill's HIGH exception fell on the
same day (task 16.4, the entry expired on 2026-10-26), so every commit that
built drill-app (the definition commits 1 to 3 and the exception-file
commits 9, 11 and 12: runs 40330192598, 40330289146, 40330379034,
40330936640, 40331123924, 40331224851) was also red at the build's scan gate
with `drill-app: 1 uncovered within the aperture (0 CRITICAL, 1 HIGH; Req
6.1): CVE-2025-30204 ... An expired exception counts as uncovered.`: task
16.4's gate half, seen six more times. The chart commits ran the e2e suite,
red where the chart could not be proved or installed. None of this touched
the refusals below.

**Two refusals name their cause in the log only.** The revocation record's
schema check (yamale) and the chart gate (kyverno apply) fail the step and
print what they refused to the job's log, with no GitHub annotation; the
step's failure is the evidence here, the lines are the owner's to read.
Noted as a follow-up in `tasks/todo.md`. The pin lint, as its scope note
says, does not read a chart's split `repository`/`tag`/`digest` values; the
Renovate manager fixture step does, and refused the two malformed chart
pins beside the gate.

| # | Row | Commit | The violation | Refused by | The line |
| --- | --- | --- | --- | --- | --- |
| 1 | 1.6 | b15aa92 | the builder image reference without its digest | validate 40330192365, the pin lint | `floating reference 'dhi.io/golang:1.27.3-alpine3.23-dev'`, pin by digest |
| 2 | 1.11 | e078b9c | the source's authenticity class none | validate 40330289237, the pin lint | `class 'none' declares that nothing verifies this upstream ... (Req 1.11)` |
| 3 | 1.12 | 3c27e14 | a dhi.io package repository ending in /community | validate 40330379027, the pin lint | `... is not of shape dhi.io/apk/<distro>/<release>/main or dhi.io/deb/<distro>/main (Req 1.12)` |
| 4 | 1.18 | cd8e24f | valkey-compat out of the active set, valkey in | validate 40330473877, the active-set lint | `the active set splits the source repository group 'valkey-io/valkey' ... (Req 1.18)`, and the published group |
| 5 | 4.8 | 1e1e194 | the compat decision's review-by in the past | validate 40330564462, the compat lint | `review_by 2026-10-01 has passed (today 2026-10-26); record a dated re-decision ... or retire the variant` |
| 6 | 5.8 | d2a9f65 | the hardened-app chart's probe line removed | validate 40330655430, the proof lint | `active definition 'hardened-app' is deployed by chart/hardened-app/ which declares no functional probe (probe:) ... (Req 5.8)` |
| 7 | 5.10 | 12e31ad | a proof of kind smoke for hardened-app | validate 40330753122, the proof lint | `proofs entry 'hardened-app' declares kind 'smoke', which this catalogue does not implement; the kinds are chart and none ... (Req 5.10)` |
| 8 | 5.10 | 4eccb73 | a none proof for hardened-app | validate 40330843742, the proof lint | `declares a proof of kind none, but chart/hardened-app/ deploys it; one proof per definition ... (Req 5.10)` |
| 9 | 6.11 | b240b45 | the CRITICAL entry without its owner | validate 40330936728, the accepted-risk lint | `risk treatment (Req 6.11): CVE-2017-20146 is missing 'owner' (who carries this risk)` |
| 10 | 6.12 | 7f9db6c | `.trivyignore.yaml` at the root | validate 40331030587, the accepted-risk lint | `risk treatment (Req 6.12): Trivy ignore file outside triage/accepted-risk/` |
| 11 | 6.25 | cab977d | the CRITICAL entry duplicated | validate 40331124035, the accepted-risk lint | `risk treatment (Req 6.25): CVE-2017-20146 claims path 'usr/local/bin/drill-app', already claimed by entry 0` (and the stray file's line) |
| 12 | 9.18 | 587a249 | the CRITICAL's ref to no heading | validate 40331224975, the accepted-risk lint | `LOG anchor (Req 9.18): CVE-2017-20146 ref 'LOG.md#a-heading-the-log-does-not-carry-drill-1615' resolves to no heading in triage/LOG.md` (and the stray file's line) |
| 13 | 6.19 | 294c615 | the kin-openapi subcomponent with a version | validate 40333428725, the VEX product lint | `subcomponent 'pkg:golang/github.com/getkin/kin-openapi@v0.133.0' carries version 'v0.133.0'` |
| 14 | 6.39 | 198ccf6 | the statement's status under_investigation | validate 40333530634, the VEX product lint | `records status 'under_investigation': a source statement may only record not_affected or fixed` |
| 15 | 9.18 | 6d83606 | the statement's citation to no heading | validate 40333622975, the citations step | `statement CVE-2026-100351 (not_affected) cites 'triage/LOG.md#a-heading-the-log-does-not-carry-drill-1615.', which resolves to no heading` |
| 16 | 7.9 | f070e46 | `policies/restrict-registries.yaml` edited by hand | validate 40333716431, the renderings drift check | `policies/restrict-registries.yaml differs from its rendered form (Req 7.9); edit catalogue-policy.yaml and re-run scripts/render-verification.sh` |
| 17 | 7.10 | dff743a | renovate.yml's cron changed, the policy not | validate 40333818457, the workflow policy lint | `renovate.yml: schedule trigger '5 */4 * * *' differs from declared '0 */4 * * *' (Req 7.10)` |
| 18 | 9.6 | e966e58 | a withdrawn record without its advisory | validate 40333916232, step 5 `revocation record (Req 9.6)` | the step red; yamale's naming of the entry and the field in the log |
| 19 | 4.2, 4.6 | 06e5fad | the chart image pinned by tag alone | chart gate 40334006281 (require-image-digest); validate 40334006248, the Renovate fixture step | kyverno's lines in the log; the fixture step red |
| 20 | 4.3, 4.6 | 87c5e88 | the pod's runAsNonRoot false | chart gate 40334100881 (require-nonroot) | kyverno's line in the log; validate green |
| 21 | 4.2, 4.6 | f1523da | the chart image from docker.io | chart gate 40334200141 (restrict-registries); validate 40334200122, the Renovate fixture step | kyverno's lines in the log; the fixture step red |

Rows 1.6, 1.11, 1.12, 1.18, 4.8, 5.8, 5.10, 6.11, 6.12, 6.19, 6.25, 6.39,
7.10, 9.6 and 9.18 are `exercised` on these runs; 4.2, 4.3, 4.6 and 7.9
carry the re-observation. The pull request is closed with a comment once
this evidence merges. Task 16.15 is done.

**What the drill found.** The fifteen conventions held: twenty-one violations were each refused by the lint or gate that holds them, so rows 1.6, 1.11, 1.12, 1.18, 4.8, 5.8, 5.10, 6.11, 6.12, 6.19, 6.25, 6.39, 7.10, 9.6 and 9.18 are exercised and 4.2, 4.3, 4.6 and 7.9 re-observed. The validate job stops at its first failing step, and the drill's own method met that: a reset script that never removed a file the base lacked let a stray `.trivyignore.yaml` ride on eleven commits, so nine were pushed again, thirty in all. Two refusals, the revocation record's schema check and the chart gate, name their cause in the job's log only, with no annotation, a follow-up noted in `tasks/todo.md`. The pin lint does not read a chart's split pin values; the Renovate fixture step does, and refused the two malformed chart pins beside the gate.

## 2026-10-26: the drill's exception expires, the lapse on every plane (task 16.4)

*Image: drill-app. Task 16.4, conductor track `exception-lapse_20261025`
(#321, squash a9c55bb). Task 16.3 re-decided the drill's HIGH,
CVE-2025-30204 (golang-jwt `ParseUnverified`), to one day: decided
2026-10-25, expiring 2026-10-26 (#319, squash 714614f). This entry records
what every plane did with that lapse on the two days it took, each number
read as it happened: the expiry warning (Req 6.10), Trivy counting the
finding again from midnight UTC of the expiry day while this repository's
lint and compiler kept the entry live through that day (the two clocks
named in the entry of 2026-10-25), the gate refusing the finding as
uncovered (Req 6.9, first time live), and on the day after, the lint's `is
in the past`, the page's lapsed entry and the compiler's note naming the
lapse (Req 6.41, first time live). Nothing in the code changed and no new
decision was written; the lapsed entry leaves the exception file with this
entry so that the finding stays undecided for task 16.5.*

**Day one, Trivy's (2026-10-26, 13:14 to 13:37Z).** The scheduled run
40328859055 (main at a9c55bb, job 121592610063) scanned every supported
digest with the exception file as Trivy's ignorefile. The entry's
`expired_at`, 2026-10-26, read as midnight UTC of that date, was before now,
so Trivy dropped it (`pkg/result/ignore.go`, `Prune`, the pinned 0.75.0)
and the scan step reported CVE-2025-30204 on drill-app again (13:18:38Z).
The re-attestation step (Req 6.42, 6.43; 13:28:41Z) recompiled drill-app's
document from the day's reports. For the compiler the entry was still live
(`expired` means an expiry before today, and today was the expiry day), but
the report listed the finding plain, so the statement moved from `affected`
to `under_investigation` with the compiler's generic note, `uncovered at
release time in this digest's attested release-time scan report
(drill-app__0c61394798b5__linux-amd64.json); awaiting a triage decision`,
not the lapse note; its `timestamp` was carried from the previous document,
2026-10-23T14:12:33Z, the digest's release time (run 39966412724, the dhi.io
build-layer update #266; Req 6.38, 6.40), and `last_updated` became
2026-10-26T13:16:34Z, the day's report time. The statement set differed, so
the document was re-attested on the index and on both platform manifests
(read back from the registry with `cosign download attestation` on
2026-10-27, the index `drill-app@sha256:0c61394798b5...`, the manifests
`c45b99fafdfe...` and `e93535e38c24...`). The expiries step (13:37:06Z)
warned `risk treatment: CVE-2025-30204 expires in 0 days (2026-10-26)` on
`triage/accepted-risk/drill-app.yaml` line 29, the second observation of
Req 6.10 after 16.3's `1 days`. The issue step filed #325, `CVE-2025-30204:
HIGH in drill-app@sha256`, at 13:37:10Z (Req 6.3): no cve issue had existed,
the finding having arrived decided with task 16.2. The status, published to
#151 at 13:37:14Z, read the re-attested document and showed the finding
undecided, `drill-app | CVE-2025-30204 | HIGH | no | undecided | 2026-10-18 |
n/a | 8 / 90 | undecided, awaiting a triage decision`, with `undecided: 2
(oldest 8 days); decided: 11`; the first-seen date is the status's own,
carried from its previous data across the definition's digests, where the
document's `timestamp` is this digest's. The page (job 121604249709,
13:37:41Z) listed the entry on drill-app's card as lapsing, `exception
lapsing: CVE-2025-30204 expires in 0 days (2026-10-26)`, next to `undecided
1, over ceiling 0`, read on the published page that day.

**The gate (2026-10-26, 13:24 to 13:29Z).** Pull request #324 (commit
2fac0b0) put drill-app in the build matrix with one comment line in
`image/drill-app/image.yaml`, the shape of #313 and #319's first commit, and
was opened as a draft, meant to be red and never merged. Build run
40330306412 (job 121597733598) built and scanned drill-app with the same
ignorefile: the Trivy scan green at 13:27:44Z (a scan step fails on nothing),
govulncheck green, step 19 `exception tiers against KEV (Req 6.50)` green
at 13:29:25Z (the entry's one-day span within its tier), then step 20, the
scan gate, failed at 13:29:25Z with `drill-app: 1 uncovered within the
aperture (0 CRITICAL, 1 HIGH; Req 6.1): CVE-2025-30204 (HIGH
github.com/golang-jwt/jwt/v5@v5.2.1, fixed: 5.2.2). Four ways out,
strongest first: avoid (drop the component) · fix (version bump, Req 6.5) ·
prove it does not apply (OpenVEX in triage/vex/, Req 6.4) · accept or
transfer for a bounded time (triage/accepted-risk/drill-app.yaml, Req 6.7).
An expired exception counts as uncovered.`, the build gate red; validate run
40330306541 green, the lint's warning at 0 days. Req 6.9, first time live.
The same line refused the six drill-app builds of #323 that day (task 16.15,
runs 40330192598, 40330289146, 40330379034, 40330936640, 40331123924 and
40331224851): every commit of that drill that put drill-app in the matrix
was uncovered on this expired entry, alongside the violation it carried.

**Day two, the lint's and the compiler's (2026-10-27, 12:22 to 12:42Z).**
The scheduled run 40503212074 (main at 037b428, job 122185846822) started
at 12:22:14Z, six hours after its cron (GitHub's delay: the four runs before
it had started between 11:12 and 13:14Z). The scan reported the finding as
on day one (12:25:18Z). The re-attestation step (12:34:03Z) recompiled the
document with the entry now expired for the compiler too: the statement
stayed `under_investigation`, its `timestamp` unchanged at
2026-10-23T14:12:33Z, and its note became `accepted-risk exception (accept,
decided 2026-10-25) expired on 2026-10-26; the finding is still listed in
this digest's attested scan report
(drill-app__0c61394798b5__linux-amd64.json); awaiting a new decision;
tracked in https://github.com/mm-weber/dhc-pipeline/issues/325`, the issue
link appended because #325 existed by then (day one had filed it after its
own re-attestation step, which runs before the issue step). The statement
set differed by that note alone, so the document was re-attested with
`last_updated` 2026-10-27T12:23:46Z, the day's report time, on the index
and on both platform manifests, one OpenVEX attestation on each (read back
with `cosign download attestation` at 12:44Z): Req 6.41 first time live,
and Req 6.43 on a change of note alone. The expiries step (12:41:25Z)
reported `risk treatment (Req 6.11): CVE-2025-30204 expired_at 2026-10-26
is in the past` as an error annotation on line 29 of the exception file;
the step hands the lint's lines to the summary and the page and does not
fail the run, which stayed green. The status published to #151 at
12:41:31Z counted on: `drill-app | CVE-2025-30204 | HIGH | no | undecided |
2026-10-18 | n/a | 9 / 90 | undecided, awaiting a triage decision
(dhc-pipeline#325)`, `undecided: 2 (over ceiling: 0, oldest: 9 days)`. The
page (job 122194608341, 12:42:09Z) listed the entry on drill-app's card as
lapsed, `exception lapsed: CVE-2025-30204 expired_at 2026-10-26 is in the
past`, above the finding's row with its issue, read on the published page
at 12:44Z.

**The gate on day two (12:01 to 12:07Z).** The drill pull request's commit
was rebased onto main that morning (83b8fb3) so that validation ran on the
lapse day: validate run 40500526721 failed at step 9, the accepted-risk lint
(12:01:36Z), with the same `is in the past` line on line 29, Req 6.11
refusing a past expiry on a pull request for the first time; build run
40500526734 (job 122176816331) built and scanned drill-app again, the tier
step green, the scan gate red at 12:07:10Z with the line of day one. Until
the entry leaves, every pull request's validation is red on it, by design;
the Renovate pull requests of the evening before (#327, #328) had run on
day one and did not meet it.

**The entry leaves (2026-10-27).** The evidence pull request (#329)
removes CVE-2025-30204's entry from `triage/accepted-risk/drill-app.yaml`
and leaves the CRITICAL's (CVE-2017-20146, expiring 2026-11-17); the file's
header says where the HIGH went. No new decision is written: re-deciding
would end task 16.5's premise, an undecided finding carried past a lowered
ceiling. `lint-accepted-risk.sh` is green with no warning, ten refs resolve
where eleven did, validation is green again on every pull request. The next
scheduled run reads no expired entry for the finding, so its recompile
carries the generic uncovered note once more, the statement's timestamp
unchanged; the status keeps the finding undecided with its first-seen date
of 2026-10-18 and counts its age on. The drill pull request #324 is closed
unmerged with a comment after this merges; issue #325 stays open as the
finding's issue until drill 16.6 fixes it or the owner decides it.

**The gate on this pull request (2026-10-27, 12:48 to 12:51Z).** A changed
exception file names its image in the build matrix so that the gate
re-runs against it (Req 6.9), and this pull request changes drill-app's:
build run 40506336848 (job 122196521100) built and scanned drill-app with the
entry gone and its scan gate failed at 12:51:09Z with the line of day one,
the finding uncovered by nothing now rather than by an expired entry;
validate run 40506336887 green, the lint satisfied. The track's spec had not
seen this: an undecided HIGH in the drill definition refuses every pull
request that builds the definition, this one included, until drill 16.6
fixes the finding or the owner decides it, and a pull request that only
removes the lapsed entry cannot be green at that gate without deciding the
finding, which would end task 16.5's premise. The owner merges this pull
request over the red gate by the ruleset's bypass for the repository's
admin role, the one bypass this program has needed, recorded here as the
reason; the pull requests that follow (16.5's track and its policy change)
build nothing and stay green.

**The two clocks, as observed.** The entry of 2026-10-25 named the
difference from the sources; these two days showed it on every plane. On
the expiry day Trivy no longer honoured the entry: the gate refused the
finding as uncovered, the scan counted it, the document was re-attested
`under_investigation`, the status showed it undecided and an issue was
filed, while the lint warned `0 days`, the page said lapsing, the tier check
still evaluated the entry and the compiler's note did not name the lapse.
On the day after, the lint said `is in the past`, the page said lapsed and
the note named the lapse. Every component did what its own source says;
what differs is the meaning of `expired_at`: for Trivy the first day
without coverage, for this repository's three scripts the last day with it.
The difference is recorded here as the documented one, not as a defect row:
the day it costs is one of mismatched notes, not of coverage, since the
gate and the scan read Trivy's clock, the stricter. A follow-up item in
`tasks/todo.md` leaves the owner the call between aligning the three
scripts to Trivy's reading and documenting the expiry day as the first day
without coverage.

**What the drill found.** Three refusals live for the first time: the gate refused the expired entry as uncovered (Req 6.9), the lint refused a past expiry on a pull request (Req 6.11) and the compiler's note named the lapse (Req 6.41), re-attested on that change of note alone (Req 6.43). The two clocks showed: on the expiry day the gate, the scan, the statement, the status and the issue step treated the finding as uncovered while the lint, the page and the note kept the entry live; the day after, every plane agreed. The day costs mismatched notes, not coverage, so it is the documented difference, not a defect row, a `tasks/todo.md` item leaving the owner the call. Unforeseen: an undecided HIGH refuses every pull request that builds the definition, the evidence one included, merged by the ruleset's admin bypass, the first such merge of this program.

## 2026-10-27: the drill's finding over its ceiling, the alarm raised by a one-day KEV ceiling and cleared (task 16.5)

*Image: drill-app. Task 16.5, conductor track `over-ceiling_20261027`
(#330, squash 0d3eae5). The drill definition's HIGH, CVE-2025-30204, has
been undecided since task 16.4 removed its lapsed exception (#329): the
status counts its age from 2026-10-18 against the HIGH ceiling of 90 days.
No published status had ever flagged a finding over its ceiling (`over
ceiling: 0` on every run since the clocks were first published on
2026-09-06), and the page had never marked a row. The task text lowered the
HIGH ceiling to one day; that value cannot move far, because
`triage.ceilings` is read three times: as the clock undecided findings are
measured against (Req 6.47), as the tier every unexpired exception's span
must fit (`check-exceptions.sh`, Req 6.50, 6.51) and as the lint's outer
bound (`lint-accepted-risk.sh`, Req 6.11). Grafana's nine standing
transfers run 60 days each, so a HIGH ceiling under 60 days fails the daily
rescan on all nine by name and, under 30, validation on every pull request;
a ceiling of 60 puts nothing over, the finding being nine days old. The one
value this drill changed is the policy's second ceiling, `triage.kev_ceiling`
(Req 6.49), which the status applies in place of the severity's to an
undecided finding the day's KEV set lists (`status.go`, `ceilingFor`): CISA
does not list the finding, the `kev-synthetic` drill input of task 16.8
does. Nothing in the code changed; no decision was written.*

**The one-day ceiling (2026-10-27, 20:27Z).** Pull request #331 (squash
16727ab) set `kev_ceiling: 1d`, one line with a comment naming the drill
and the revert; validation green, the reader printing `1`, nothing built.
No exception covers a finding either feed lists, so no tier moved.

**The breach (2026-10-27, 20:28 to 20:45Z).** The owner dispatched
`rescan.yml` on main at 16727ab with `drill: kev-synthetic` (run
40578319282, job 122450634752) at 20:28:12Z, after the day's scheduled run
(40503212074, 12:22Z). As on every dispatch, the run attested the day's
reports and re-attested the documents that changed (register row M17):
drill-app's among them, its statement for the finding recompiled with the
generic uncovered note in place of the lapse note, the lapsed entry having
left the exception file with #329 at 13:01Z; the statement's `timestamp`
and `last_updated` unchanged (2026-10-23T14:12:33Z and
2026-10-27T12:23:46Z: `last_updated` records a change of status, action
statement, package or issue link, not of a note's wording, `compile-vex.sh`
`carry_forward`), read back from the registry at 20:50Z. The invariants
step fetched the synthetic feed in place of CISA's, the warning annotation
naming the substitution, evaluated every unexpired exception against it and
passed at 20:40:09Z: none covers the one finding that feed lists. The
status, published to #151 at 20:44:30Z, read the finding as listed and
measured it against the KEV ceiling: `drill-app | CVE-2025-30204 | HIGH |
yes | undecided | 2026-10-18 | n/a | **9 / 1** | undecided, awaiting a
triage decision (dhc-pipeline#325)`, the first row of the table, the
aggregates `findings: 42; undecided: 2 (over ceiling: 1, oldest: 9 days);
decided: 11; fixed: 29`, the JSON block carrying `kev_ceiling_days: 1`
and, on the finding, `age_days: 9`, `ceiling_days: 1`, `over_ceiling:
true`. The page (job 122459124884, 20:44:57Z) read `Decision aperture
CRITICAL, HIGH; exception ceilings CRITICAL 30 days, HIGH 90 days, KEV 1
days` in its lead, `Findings 42, undecided 2 (over ceiling 1, oldest 9
days)`, drill-app's card `undecided 1, over ceiling 1` in red, and the
finding's row marked (`class="over"`, `9 / 1`), read on the published page
at 20:50Z. Req 6.47's over-ceiling flag, first time live; the alarm is the
published number and the marked row, nothing fails on it. The status and
the page read KEV yes on the drill definition until the next scheduled run
reads CISA's feed again (M26).

**The revert (2026-10-27, 20:52Z).** Pull request #332 (squash
ebd0f65) restored `kev_ceiling: 14d` the same day, the comment
recording the run; no scheduled run read the one-day value.

**The clear (2026-10-28, 13:08 to 13:35Z).** The scheduled run
40693681245 (main at 8ea59f4, job 122834693772) read CISA's feed, which does not
list the finding, and measured it against the HIGH ceiling again: the
status published to #151 at 13:35:20Z read `drill-app | CVE-2025-30204
| HIGH | no | undecided | 2026-10-18 | n/a | 10 / 90 | undecided,
awaiting a triage decision (dhc-pipeline#325)`, the aggregates `undecided:
2 (over ceiling: 0, oldest: 10 days)`, the policy block
`kev_ceiling_days: 14`; the page (13:35:50Z) read `KEV 14 days` in its
lead, `over ceiling 0` on the card, the row unmarked. The alarm was the
value's and left with it. The window in which the one-day value stood,
20:27:46Z to 20:52:45Z on 2026-10-27, held the dispatch and no scheduled
run.

**What the drill found.** One policy value, `triage.ceilings`, is read
three ways, and the drill could not use it: a HIGH ceiling that puts a
ten-day-old finding over it re-tiers every standing exception and refuses
the lint's bound. The follow-up item in `tasks/todo.md` leaves the owner the
call on separating the decision clock from the exception tier. Read on the
same evening: the re-attestation of 2026-10-27 12:34Z recorded in the entry
above differed from the attested document by the lapse note and the
appended issue link together, and `last_updated` moved for the link, which
the compiler counts as decision-bearing content, not for the note.

## 2026-10-27: the fail-closed release gate refuses the drill's release, the digest frozen (task 16.9)

*Image: drill-app. Task 16.9, conductor track `fail-closed-release_20261027`
(#333, squash 06c9b6e). The release path pushes an image by digest, scans
every platform manifest of the pushed digest with the compiled VEX
documents and the unexpired exceptions (Req 2.8) and only then signs,
attests and tags (Req 2.9). With `release.fail_closed` off, an uncovered
finding releases as an `under_investigation` statement (Req 2.12); with it
on, the gate step names the finding per platform manifest and exits, so
nothing is signed, attested or tagged and the digest, referenced by no tag,
is frozen (Req 2.11, 2.13). The switch had been off since the criteria
landed and the gate step skipped in every build job. The drill definition
supplied the uncovered finding: CVE-2025-30204 on drill-app, without an
exception since task 16.4 removed the lapsed entry (#329) and without a
decision. Nothing in the code changed; no decision was written; the way
out the gate offers is drill 16.6's fix.*

**The switch on (2026-10-28, 12:47Z).** Pull request #334 (squash 8ea59f4)
set `fail_closed: true`, one line with a comment naming the drill and the
revert; validation green (`release-policy.sh . check` accepts the text),
nothing built.

**A release before the switch (2026-10-28, 11:35 to 11:45Z).** The owner's
first dispatch of `build.yml` for drill-app (run 40681096763, main at
06c9b6e, the track's squash) started before the switch existed on main,
on a step list of mine that had put two of the owner's actions under one
number. The pull request gate runs on pull requests only, so the run took
the switch-off path as the policy prescribes: the image pushed by digest,
the release-time scan reporting the finding on both platform manifests,
the gate step skipped, the reports attested (11:43:38Z), the document
compiled with CVE-2025-30204 `under_investigation` and the release-time
note (Req 2.12), signed (11:45:15Z) and the three tags moved to the new
digest `sha256:bfe9a515ce9a...` at 11:45:21Z. Two things that release
showed, read back from the registry: the compiled document's timestamps
for both findings are the release scan's, 2026-10-28T11:43:23Z, since the
release-time compile reads no previous document and a rebuilt digest's
statements start their clock at its release, while the status carries the
finding's first-seen date, 2026-10-18, from its own data across the
definition's digests; and the digest the tags left, `sha256:0c61394798b5...`,
is now referenced by no catalogue tag and so frozen by nature (Req 2.11),
the first digest of this catalogue to be. Both are recorded, neither was
the drill.

**The refusal (2026-10-28, 12:52 to 13:01Z).** The owner's second dispatch
of `build.yml` for drill-app (run 40691384018, main at 8ea59f4, job
122826840522) met the switch. The image was pushed by digest at 13:00:17Z,
`sha256:925dd22c2ead334b193b82447e994142be241714883d0c99e832700869ba1736`,
an index of two platform manifests (amd64 `sha256:b6abf5bfb3db...`, arm64
`sha256:77f25853638b...`); the release-time scan (13:00:34Z) reported the
finding on each; the gate step failed at 13:00:34Z with `drill-app: 2
uncovered finding(s) in the release-time scan of sha256:925dd22c2ead...:
CVE-2025-30204 (HIGH github.com/golang-jwt/jwt/v5@v5.2.1, fixed: 5.2.2).
The declared fail-closed setting is enabled, so this digest is signed by
nothing, attested by nothing and carries no tag (Req 2.13). It stays
frozen and pullable by digest; the ways out are the same four the gate
offers.`, the count being one per platform manifest and the summary
carrying the table; the steps that attest the reports, compile the
document, sign and tag did not run, and the build gate was red at
13:00:54Z. Req 2.13, first time live. The registry, read at 13:01Z: the
manifest is served by its digest (an OCI index, HTTP 200), `cosign
download signature` answers `no signatures associated`, `cosign download
attestation` returns nothing, and of the repository's 51 tags none
references the digest, the three catalogue tags still on
`sha256:bfe9a515ce9a...`: frozen as Req 2.11 defines it, by the gate's
hand this time.

**The switch off (2026-10-28, 13:52Z).** Pull request #335
(46353ef) restored `fail_closed: false` the same day, the comment
recording the run. No scheduled rebuild ran while the switch was on: the
day's had published at 10:50Z, before #334.

**The frozen half (2026-10-28, 13:08 to 13:35Z).** The scheduled rescan
40693681245 (main at 8ea59f4) enumerated drill-app's catalogue tags and
the one digest they reference, `sha256:bfe9a515ce9a...` (released that
morning), scanned and attested that one and listed it alone in the status
data; the frozen digest `sha256:925dd22c2ead...` appeared nowhere, neither
scanned nor re-attested (Req 2.11), nor did `sha256:0c61394798b5...`, the
digest the tags had left. The way out the gate named is drill 16.6's fix;
until then every release of the definition under the switch would be
refused the same way, and with the switch off, published as
`under_investigation` as the first dispatch was.

**What the drill found.** The release gate under the switch does what Req 2.13 says, first time live: the release-time scan named the finding per platform manifest, the gate exited before the attest, compile, sign and tag steps, and the digest stayed pullable with no signature, no attestation and no tag, frozen by the gate's hand (Req 2.11); the scheduled rescan listed it nowhere. With the switch off, the same finding released as an `under_investigation` statement (Req 2.12). Two readings came from that release: a rebuilt digest's statements start their clock at its release, while the status carries the first-seen date from its own data; and the digest the tags left is frozen by nature, the first of this catalogue. One deviation: the first dispatch started before the switch existed on main, two of the owner's actions having been put under one step number.

## 2026-10-28: the drill's findings fixed, the issue closed on the attested SBOMs, the fix clock (task 16.6)

*Image: drill-app. Task 16.6, conductor track `drill-fix_20261028` (#341,
squash a403884). The drill definition carried two findings on purpose
(entry of 2026-10-18): CVE-2017-20146, CRITICAL, `github.com/gorilla/handlers`
v1.2.1, accepted under an exception until 2026-11-17, and CVE-2025-30204,
HIGH, `github.com/golang-jwt/jwt/v5` v5.2.1, undecided since its lapsed
exception left the file (task 16.4), its issue #325 open since 2026-10-26,
named by the fail-closed gate on 2026-10-28 as a finding with four ways
out (task 16.9). This entry takes the fix, the catalogue's lane between
upstream releases (register row M10, the cert-manager entries of 2026-09-02
and 2026-10-12): the modules bumped in the definition's fetch phase, the
drill's source keeping its go.mod on purpose. Nothing in the code changed;
no VEX statement was written; the drop of the bump step is drill 16.7's.*

**The bump (2026-10-28, 20:51 to 21:07Z).** Pull request #342 (commit
987fa12, squash 57ebed4) added one `go/bump@v2` step before the build step
in `image/drill-app/image.yaml`, in the drill's work directory, bumping
`github.com/gorilla/handlers` to v1.3.0 and `github.com/golang-jwt/jwt/v5`
to v5.2.2, each with its Renovate marker. The pull request's build of
drill-app (run 40766991968, job 123093855402) was green by the fix: the
Trivy scan at 20:55:24Z with nothing uncovered, govulncheck at 20:57:08Z
reaching no vulnerable symbol, the Grype second opinion skipped for want
of a CRITICAL, the tier step and the scan gate green at 20:57:09Z with no
annotation at all, the first green gate on this definition since it joined
the catalogue. Validation green. The owner merged at 21:07:13Z.

**The release (2026-10-28, 21:07 to 21:18Z).** Main's push build (run
40769247657, job 123101712904) pushed the image by digest at 21:16:03Z,
scanned both platform manifests at 21:16:10Z with nothing within the
aperture (the fail-closed gate step skipped, nothing to refuse), attested
the reports (21:16:31Z), compiled the digest's OpenVEX document, signed
(21:18:26Z) and moved the three catalogue tags at 21:18:31Z to
`sha256:5cacd03bc770fd5374674ce3c8b0e7fd4d4342a66438668f78d1cbe7dcb00d77`.
Read back from the registry at 21:22Z: the OpenVEX attestation carries no
statement at all, the CRITICAL's unexpired exception publishing nothing
because the report lists nothing to suppress (Req 6.38), and the two SPDX
SBOMs attested to the index list `github.com/golang-jwt/jwt/v5 v5.2.2` and
`github.com/gorilla/handlers v1.3.0`, the evidence the lifecycle grades a
closure on (Req 6.56). The digest the tags left, `sha256:bfe9a515ce9a...`
of that morning, is referenced by no tag any more and frozen (Req 2.11),
the third of the drill's digests to be.

**The closure and the clock (2026-10-28 23:33Z to 2026-10-29 00:03Z).** The
owner dispatched `rescan.yml` on main at 57ebed4 (run 40788144199, job
123166403693) rather than wait for the next scheduled run, a release of
attestations as every dispatch is (register row M17), with nothing else on
main to attest. The scan step read the new supported digest; the lifecycle
step found CVE-2025-30204 in no supported digest's attested report and
closed the issue, #325, at 23:49:53Z with the comment naming every
supported digest examined, seven repositories with their platform
manifests, and the reports' scanner and database versions, trivy 0.75.0
and the database of 2026-10-28T19:18Z (Req 6.52), the label
`resolved:fixed` (Req 6.56): the attested SPDX SBOMs of the supported digest list `github.com/golang-jwt/jwt/v5 v5.2.2`, the fixed version. The status, published to #151 at
00:02:32Z and dated 2026-10-28, the run's day, listed both findings as
fixed on 2026-10-28, 10 days
after their first-seen date of 2026-10-18 (Req 6.46), the aggregates
`findings: 45; undecided: 4 (over ceiling: 0, oldest: 7 days); decided: 10; fixed: 31`, the median days to fix unchanged at 4 (two tens among thirty-one fixed findings); the page (00:03:09Z) showed
drill-app's card with `CRITICAL 0 · HIGH 0; undecided 0, over ceiling 0; fixed 3`, the three fixed findings listed beneath (the drill's two and CVE-2026-111943, fixed by the rebuild of 2026-10-24). One reading to know: the status keeps the CRITICAL's decision text, `accept, accepted risk until 2026-11-17`, on the fixed row until the entry leaves the file, which this entry's pull request does.

**The exception retired (2026-10-28).** The evidence pull request (#344)
removes CVE-2017-20146's entry from `triage/accepted-risk/drill-app.yaml`
as moot, the file kept with an empty list for drill 16.7's re-decision;
the lint accepts the empty lane (nine refs resolve where ten did). The
fix clock on this definition is the program's: two findings first seen on
2026-10-18, decided the same day, one lapsed on 2026-10-26, both fixed on
2026-10-28 by the lane the catalogue uses for its real images. Drill 16.7
drops the bump step and brings them back.

**What the drill found.** The fix lane between upstream releases (register row M10) clears the drill's findings as it does the real images': one `go/bump@v2` step in the fetch phase, and the gate on this definition was green for the first time since it joined the catalogue, with no annotation at all. The closure runs on evidence: the lifecycle found CVE-2025-30204 in no supported digest's attested report, and the issue, #325, closed as `resolved:fixed` with every digest examined and the scanner and database versions in the comment (Req 6.52, 6.56), the attested SBOMs listing the fixed versions. An unexpired exception publishes nothing when the report lists nothing to suppress (Req 6.38), and the status keeps the CRITICAL's decision text on the fixed row until the entry leaves the file. The fix clock is the program's: first seen 2026-10-18, both fixed 2026-10-28, ten days (Req 6.46).

## 2026-10-29: the drill's HIGH brought back for a day, the issue reopened on the lapse (task 16.7)

*Image: drill-app. Task 16.7, conductor track `drill-regression_20261029`.
Task 16.6 fixed the drill definition's two findings in its fetch phase and
the rescan closed CVE-2025-30204's issue #325 as `resolved:fixed` on the
attested SBOMs (entry of 2026-10-28). No fixed finding has ever returned to
this catalogue, so the lifecycle's reopen (Req 6.57) has never run. This
entry brings the HIGH back, one module, the CRITICAL staying fixed, and
records what the rescan does with a finding it had seen leave.*

**The way back.** A regression is a pull request that builds the definition
with the vulnerable module again, and the pull request gate refuses an
uncovered finding by name (Req 6.1), as it should; merging over it would
be a bypass of the gate, which no maintainer does to a catalogue. The
maintainer's move when a vulnerable module must ship for a while is a
bounded acceptance (Req 6.7), and that is the path this drill takes: the
pull request removes `github.com/golang-jwt/jwt/v5` from the bump step and
accepts the finding for one day, the entry below. From midnight UTC on the
expiry day Trivy no longer honours the entry (task 16.4's first clock), the
daily report lists the finding as reported, and the lifecycle reopens the
issue; the entry leaves the file that day, before the lint's second clock.

### ACCEPT: the drill's HIGH brought back for one day, the regression drill

The finding, the module and the reachability are those of 2026-10-18
(govulncheck reaches `ParseUnverified` in the binary), and the fix is
known and was in place from 2026-10-28; it is removed on purpose, for one
day, so that the finding returns to the supported digest's report and its
closed issue reopens, the observation task 16.7 exists for. The other
treatments do not fit: `not_affected` is forbidden by the reach, a fix
would end the drill before it starts, and transfer has no owner but the
owner.

**Decision: accept** (owner's call, 2026-10-29, confirmed by merging the
pull request that carries this entry; `decided_at` 2026-10-29, `expired_at`
2026-10-30: one day, the shortest span that keeps the release's own gate
green, the shape of the re-decision of 2026-10-25). The entry is written in
`triage/accepted-risk/drill-app.yaml` with its reasoning here.

**Exit condition:** the lapse is intended. On 2026-10-30 the scheduled
rescan reads the finding as reported again, reopens #325 and publishes it
undecided with first seen 2026-10-18 carried; the evidence pull request of
that day removes the lapsed entry and records the run. The finding then
stays undecided, with no second fix and no second exception, until the
definition retires with task 16.16.

**The regression released (2026-10-29, 23:39 to 23:55Z).** The track
merged at 23:39Z (#347, squash c0c8850) and the regression pull request
#348 (commit db12bd7, squash ec90a95) at 23:47Z: the HIGH's bump removed
from the step, the CRITICAL's kept, the entry above in the exception file.
The pull request's build of drill-app (run 40974710663) was green at the
gate by the exception, the tier step within the 90-day ceiling, govulncheck
naming `ParseUnverified` again. Main's push build (run 40975473407, job
123802336198) pushed the image by digest at 23:53:31Z and scanned it at
23:53:38Z, before midnight, so the exception was honoured: the compiled
document carries one statement, CVE-2025-30204 `affected` with the action
statement timestamp of 2026-10-29, signed at 23:55:01Z, the three tags
moved to `sha256:d5d9bb51146f8dc60bc0c5fc44166a2b266484c75c2b3363dfc44e7dad771fa4`
at 23:55:04Z; the SBOMs list `github.com/golang-jwt/jwt/v5 v5.2.1` and
`github.com/gorilla/handlers v1.3.0` (read back from the registry at
00:05Z). The fixed digest of 2026-10-28, `sha256:5cacd03bc770...`, is
referenced by no tag any more and frozen (Req 2.11).

**The reopen (2026-10-30, 13:06 to 13:27Z).** The scheduled run
41060449312 (main at ec90a95, job 124078557157) scanned the supported digest with
the exception file as Trivy's ignorefile; the entry's `expired_at`,
2026-10-30, read as midnight UTC, was before now, so Trivy dropped it and
the report listed CVE-2025-30204 as reported. The lifecycle found the
finding named by a closed cve issue reported again on a supported digest
and reopened #325 at 13:19:27Z with the comment `Reopened by the rescan (Req 6.57): CVE-2025-30204 is reported again on a supported digest.` naming `ghcr.io/mm-weber/dhc/drill-app@sha256:d5d9bb51146f...` with its three tags and both platform manifests (`sha256:b0baea633a16...`, `sha256:d1ae8a0ae416...`), each HIGH, and `scanner trivy 0.75.0, vulnerability database updated 2026-10-30T07:16:25Z`, removing
`resolved:fixed` (Req 6.57, first time live). The status, published to
#151 at 13:26:29Z, listed the finding undecided again with first seen
2026-10-18 carried, `drill-app | CVE-2025-30204 | HIGH | no | undecided | 2026-10-18 | n/a | 12 / 90 | undecided, awaiting a triage decision`, its age 12 days, the fixed date gone
from the row; the aggregates `findings: 45; undecided: 4 (over ceiling: 0, oldest: 12 days); decided: 10; fixed: 31`; the page (13:26:50Z) showed
drill-app's card with `CRITICAL 0 · HIGH 1; undecided 1, over ceiling 0; fixed 2`. The expiries step warned `expires in 0 days (2026-10-30)` and the page listed the entry as lapsing, the day between the two clocks as on task 16.4's first day.

**The entry leaves (2026-10-30).** The evidence pull request (#351)
removes the lapsed entry from `triage/accepted-risk/drill-app.yaml` the same
day, before the lint's second clock turns validation red; the lane stays,
empty, for task 16.16. A changed exception file puts its image in the
build matrix (Req 6.9), so this pull request built drill-app and its scan
gate refused the finding by name (run 41063600623, 13:33:42Z), nothing
covering it now; validation green. As with task 16.4's evidence (#329), the
only green way out would decide or fix the finding, which the program
keeps undecided for its retirement, so the owner merges over the red gate
by the ruleset's admin bypass, the second such merge, recorded here; the
track's plan had not named it in advance, the deviations log does. No second fix and no second exception: the finding
stays undecided, its issue open, until the definition retires. The program
has now seen the drill's HIGH decided, re-decided against the KEV ceiling,
lapsed, over its ceiling, refused at the release gate, fixed with its clock
published, and brought back with its issue reopened, each on the catalogue's
real machinery.

**What the drill found.** The lifecycle reopens what it closed: the rescan found a finding named by a closed cve issue reported again on a supported digest and reopened the issue, #325, naming the digest and the scanner and database versions, the `resolved:fixed` label removed (Req 6.57, first time live); the status carried the first-seen date of 2026-10-18 through the fix and the return. A regression enters by a bounded acceptance (Req 6.7), since the gate refuses an uncovered finding by name (Req 6.1); the one-day entry kept the release green, and the day between the two clocks showed as on task 16.4's first day. The evidence pull request, building drill-app on its changed exception file (Req 6.9), was refused at the scan gate and merged by the ruleset's admin bypass, the second such merge, recorded in the deviations log. The finding stays undecided until the definition retires.

## 2026-10-30: the drill definition's directory removed, its active-set entry refused by name (task 16.11)

*Image: drill-app. Task 16.11, conductor track `active-set-entry_20261030`
(#353, squash af626ea). The task's deactivation half ran for real on
2026-10-19, when grafana left the active set by the documented switch
(#290): the matrices and the tracking scope excluded it, no digest or tag
followed, and the replayed bump was refused by name (entry of 2026-10-19).
One refusal of the task had never run: an active-set entry naming a
definition with no directory under `image/` (Req 1.19). This entry records
it on a drill branch, never merged, in two commits, because the tree's
guards meet a removed directory in an order worth reading.*

**Commit 1, the directory alone (2026-10-30, 22:00Z).** Pull request
#354, a draft, removed `image/drill-app/` and nothing else, the active set
and the exception lane's filename still naming drill-app. Validation
(run 41135094891) failed at step 9, the accepted-risk lint (22:00:25Z) with `risk treatment (Req 6.11): no image definition 'image/drill-app/image.yaml'`:
the lane file names a definition that does not exist, the filename being what ties its exceptions to an image, so the lane's own guard spoke before the active set was read. The build (run 41135094902): its affected-definitions job failed at its first step, reading the active set through the same reader, with `active_definitions: active_set entry 'drill-app' has no definition: image/drill-app/image.yaml does not exist (Req 1.19) (Req 1.13)`, the build gate red at 22:00:30Z; the e2e workflow's affected-components job (run 41135094774) failed on the same line, the e2e gate red at 22:00:27Z. The Req 1.19 line therefore appeared on the first commit already, in the two matrix jobs, while validation had stopped one step short of its own.

**Commit 2, the lane removed as well (2026-10-30, 22:02Z).** The
second commit removed `triage/accepted-risk/drill-app.yaml` too, empty since
task 16.7. Validation (run 41135329824) passed the accepted-risk lint and
failed at the active-set step (22:02:18Z) with `active_definitions: active_set entry 'drill-app' has no definition: image/drill-app/image.yaml does not exist (Req 1.19) (Req 1.13)`, the
reader's refusal surfaced by `lint-active-set: the active set is malformed
(Req 1.19); nothing else checked`: Req 1.19, first time live. The build
(run 41135329854): the affected-definitions job red on the same line again, the build gate red at 22:02:21Z, the e2e gate (run 41135329816) likewise at 22:02:22Z. The proofs entry for drill-app
(`catalogue-policy.yaml`, kind none) stayed; the probe lint runs after the
active-set step and was not reached.

**What the drill found.** The guards stand in an order: a lane file for a
definition that does not exist is refused before the active set is read,
so a pull request that forgets the policy entry hears first about the
exception file it also forgot, and about the entry only once that is
gone; both name the definition, and neither lets the tree pass. The
retirement (task 16.16) removes the directory, the entry, the lane and the
proofs entry together, through the switch, and this entry is the record
of what refuses a retirement done by halves. The drill pull request is
closed unmerged with a comment after the evidence merges.

## 2026-11-01: the switches, one run each: every rebuild published, the page off, the deployment refused (task 16.13)

*Images: the seven active definitions. Task 16.13, conductor track
`switches_20261030` (#356, squash c0177f6). Two declared switches flipped
for one day through #357 (merged 2026-10-31, 14:28Z, squash 438d456) and
back through #359 (merged 2026-11-01, 21:25Z, squash 2338535):
`release.publish_policy` always, so the scheduled rebuild publishes every
active definition whatever the comparator says (Req 2.17), and
`release.page` false, so the scheduled rescan skips the page and the served
page keeps the previous day's data (Req 6.61's disabled branch). The track's
heading named 2026-10-31; the flip merged after that day's scheduled runs,
so the runs fell on 2026-11-01, the policy being read at run time, and this
entry carries that date. The heading's third clause, the deployment refused
(Req 6.62), is the owner's Pages action, taken on 2026-11-03 and 2026-11-04
and recorded at the end.*

**The rebuild (2026-11-01, 11:31Z to 12:49Z).** Run 41302227631, the
scheduled build. Seven build jobs green, every one of them through the
release path with its tags step run: drill-app (11:46Z), valkey (11:54Z),
hardened-app (11:54Z), valkey-compat (12:08Z), cert-manager-webhook
(12:10Z), cert-manager-cainjector (12:22Z), cert-manager-controller
(12:49Z); the gate green at 12:49:56Z. The registry read after the run:
every full-release tag on a new digest, the previous one frozen and
pullable by digest. hardened-app 0.1.1 from sha256:1e0a053f0692 to
sha256:a3b9fe126a6b (0.1.0 stays on sha256:c559928e156c, a frozen
release); cert-manager-controller 1.21.2 from sha256:cad69ac59c4c to
sha256:063e4628ce11, cert-manager-webhook from sha256:ad4f03f116fd to
sha256:14a467e50b51, cert-manager-cainjector from sha256:14bdbed1a189 to
sha256:b9db8a1d2edb; valkey 9.1.2 to sha256:430ad9dcbb67 and its compat
variant from sha256:50d00b8eafab to sha256:d41927dda080; drill-app 0.1.0
from sha256:d5d9bb51146f to sha256:cf147012fad2. Grafana, inactive,
untouched on sha256:89c5680a868b. The new drill digest's attested OpenVEX
document (compiled 2026-11-01, 11:43:53Z) carries CVE-2025-30204
`under_investigation`, the undecided HIGH of #325 republished as the costs
named before the merge said it would be; its statement clock restarted with
the digest, the follow-up item seen by 16.9. The jobs' summaries, where the
comparator's verdict and the policy are printed side by side, were not read
from here: the logs and summaries sit behind a host this environment cannot
reach, and the tags step's run in all seven jobs is the policy's effect
that the API shows.

**The rescan (2026-11-01, 13:34Z to 13:58Z).** Run 41311884446, the
scheduled rescan, green. Step 29, "upload the catalogue page (Req 6.61)",
skipped; the job "publish the catalogue page" skipped with it, the
read-back step (Req 6.62) never reached. The served page, read on
2026-11-01 after the run: "generated 2026-10-31", the previous day's run,
with that day's numbers. The status issue and the attestations of the day
unaffected: the page is the one artifact the switch withholds, and the page
says its own date, which is how a withheld page is told from a current one.

**The revert and the days after.** #359 set both switches back with their
lines' comments naming the two runs. The scheduled rebuild of 2026-11-02
(run 41448321935, 12:53Z) built all seven locally and published none, the
comparator's verdict kept under on-change: Req 2.15 re-observed the day
after its counterpart. The scheduled rescan of 2026-11-02 (run 41478864444,
16:10Z) uploaded and deployed the page and its read-back passed, the page
generated 2026-11-02 (Req 6.61 again, 6.62's passing branch).

**The chart digests (Req 3.12).** Renovate's runs of 2026-11-01 opened #360
(cert-manager's three pins, 14:52Z), #361 (hardened-app's pin, 14:52Z) and
#362 (valkey's compat pin, 20:22Z), every digest in them the one the
rebuild had published. Their automerge waited on the e2e gate, which had
been red on every chart-deploying job since 2026-10-28 (last pass run
40579021551 of 2026-10-27, first failure run 40635146998) for a cause
outside the repository: GitHub's `ubuntu-latest` moving to Ubuntu 26.04,
whose Docker 29 saves images from the containerd image store in a shape
kind 0.33.0's loader cannot import (kind issue 3795). Nothing had merged
through that lane in the six days, so the gate's state went unread until
these pull requests arrived. #363 (merged 2026-11-02, squash d9ad1f2)
pinned the suite's job to `ubuntu-24.04`; #364 (merged 2026-11-03, squash
d38c61f) names the runner image in every run and fails by name on that
store. With the gate green again, #360 merged 2026-11-03 at 12:02:47Z
(squash a612686) and #361 at 14:19:23Z (squash e1643ae), each inside a
Renovate pass the owner dispatched (runs 41632269872 and 41652365223), one
merge per pass: the ruleset's up-to-date rule puts the remaining branches
behind main after every merge, and Renovate rebases them on its next pass.
GitHub's scheduler had dropped Renovate's passes of 22:00Z on 2026-11-02
and 06:00Z and 10:00Z on 2026-11-03 (the one of 11:44Z rebased, run
41629967221). #362 merged at 19:19:31Z (squash 741bebe) inside the scheduled pass
41701850184, the first scheduled pass GitHub ran after the two dispatches,
three digest pull requests in three passes.

**What the drill found.** The policy is read at run time, so a day's
switch runs from the flip's merge to the revert's merge, and a flip merged
after the day's scheduled runs reaches the next day's: the entry's date
follows the runs, not the plan. The always policy costs seven digests and
freezes seven; Renovate's digest pull requests follow within hours and
merge behind every required check, so a red gate anywhere in the chart
lane holds Req 3.12 without a word, and here the digest pull requests were
what made a six-day failure of the e2e gate visible (#363, #364). The page
switch withholds the page alone and the served page carries its own date,
the one signal a reader has. Several green Renovate pull requests under the
up-to-date rule land one per pass; a merge queue would land them in
sequence without the passes, a candidate for the register.

**The deployment refused (Req 6.62), 2026-11-03 to 2026-11-04.** The
owner's action, in two steps. An unpublish of the site in the Pages settings
at 21:22Z on 2026-11-03 would not have done: GitHub keeps the site's
configuration and the next successful workflow run creates a new deployment
(its documentation says so), so the owner deleted the site at 21:30Z by
setting the source to "Deploy from a branch" and the branch to "None", the
Pages API answering 404 from then on and the page URL with it. The owner's
rule, stated that evening and recorded: a drill dispatches its runs, the
scheduler being exercised daily for months, so both runs below are
dispatched where the track's text said scheduled. The dispatched rescan
41748083578 (2026-11-04, 00:36:23Z) ran its rescan job green through the
page artifact's upload (00:55:22Z) and failed in the page job at "deploy
the catalogue page (Req 6.61)" at 00:55:33Z with `Error: Failed to create
deployment (status: 404) with build version
21a5240c9982f9435ec9bb237e902add4a44235d. Ensure GitHub Pages has been
enabled`, the read-back step skipped behind it, the run a failure, the site
404: the disabled site and the failed deployment of the row's wording, by
name, for the first time. The owner set the source back to GitHub Actions
(the API showed the site again at 01:24:01Z, no deployment yet) and
dispatched the rescan 41753888464 (01:24:54Z): the page job deployed at
01:45:21Z, the read-back passed (step 3, Req 6.62), the page served with
"generated 2026-11-04" naming that run. Two dispatched rescans on
2026-11-04 before 02:00Z, two attestation releases (register row M17), the
cost of the branch.

## 2026-11-05: the drill definition's tag moved by its maintainer, the first true mismatch, decided and restored (task 16.10)

*Image: drill-app. Task 16.10, conductor track `auth-mismatch_20261105`
(#367, squash ec04bfd). Every active definition's authenticity signal is
re-verified once a day inside the rescan (Req 3.10, task 11.3): drill-app
declares `signed-commit`, its pinned tag `v0.1.0` at commit b7868d7a whose
signature GitHub reports as valid. The check had run daily since
2026-09-07 and fired only on unreadable reads (2026-09-16, six issues from a
rate-limited API, the incident Req 3.13 corrects); no signal had ever moved.
This entry records the first true mismatch, induced by the definition's own
maintainer, and what the catalogue did with it. By the owner's rule of
2026-11-03 the runs are dispatched; each is a release of attestations
(register row M17).*

**The tag moved (2026-11-05, 10:29Z).** In `mm-weber/drill-app`, from a
detached checkout of the pinned commit, the owner created an unsigned empty
commit d273710 (10:29:00Z) and moved `v0.1.0` onto it as an annotated,
unsigned tag (object 726afc2, tagger 10:29:12Z), pushed with force; the
branch `main` untouched, the repository's three rulesets being branch rules
with no word on tags. One push, both of the check's conditions: the tag no
longer at the pinned commit, and no valid signature on what it points at.
The owner's action preceded the track's pull request by the hour; the plan
logs it.

**The mismatch reported (10:31Z to 10:46Z).** The dispatched rescan
42011386908 (10:31:18Z) failed at step 15, "authenticity signals (Req 3.10,
3.13, 4.9)", with `check-authenticity: drill-app (signed-commit, v0.1.0):
tag v0.1.0 now points at d27371001ef9, the definition pins b7868d7a6f41: the
tag moved (Req 3.10)`; the rescan job ended red at 10:45:59Z, and every step
after the check still ran, the status compiled and published to the status
issue, the page uploaded, deployed at 10:46:19Z with its read-back green:
review disposition D1, a supply-chain signal suspends nothing else. The step
filed #368 at 10:39:51Z, "Supply-chain signal: drill-app (signed-commit,
v0.1.0) failed re-verification", label `supply-chain`, its body naming the
definition, the class, the ref and the finding, and saying what the design
says: evidence, not a decision; the pinned content unchanged; every
published image still verifying against its own signature; the rescan
failing daily and the issue open until someone decides. No build of
drill-app fell inside the window (the scheduled rebuild of the day had not
run), so the build's own refusal of a moved tag, the fetch's checksum being
the pinned commit, stayed unexercised today.

**The decision and the restore (10:54Z).** The owner's decision, register
row M18: a drill, the tag moved by its own maintainer, no key rotated, no
upstream publishing changed, nothing compromised. The original tag object
ca6144e6 (signed, valid, at b7868d7a) was pushed back at 10:54Z with force
(`+ 726afc2...ca6144e v0.1.0`), the API reading the tag at that object and
the object at the pinned commit, verified. The dispatched rescan 42014582733
(10:54:35Z) passed the authenticity step, filed nothing, and ended green at 11:14:56Z, the status and the page published as on any day. #368 was closed by the owner at 11:55:39Z with the decision as
its reason.

**What the drill found.** The signal measures exactly what it says, a tag
and a signature, and reports the two shas side by side; the issue it files
reads as a question to a human, and nothing closes that question but a
human, which is the register's row M18 working as written. A moved tag is
also refused by the build's fetch on the pinned commit, so the catalogue
holds a moved upstream twice: in the daily report and at the next build.
The window ran 25 minutes; the restore is one push of a known object, which
is why this entry names it.

## 2026-11-05: a report through the private channel, handled and closed as a drill (task 16.14)

*Image: drill-app, the report's subject. Task 16.14, conductor track
`private-report_20261031` (#358, squash dcda06f). SECURITY.md names one
channel for vulnerability reports, GitHub private vulnerability reporting on
this repository, and the rescan asserts daily that the channel is enabled
(Req 9.3, exercised 2026-09-08). No report had ever arrived, so the
receiving half (Req 9.2) and the handling the policy implies had never run.
The track's heading named 2026-10-31, the day it was opened; the report was
filed on 2026-11-05, and this entry carries that date.*

**The channel cannot be self-tested (2026-11-02).** The owner's first
attempt, from the repository's own account: the Security tab offered the
admin's "Open a draft security advisory" form, not the report form, and the
REST report endpoint answered 403, "You are not authorized to report
advisories in this repository via private vulnerability reporting"
(21:20:31Z). GitHub's documentation confirms it: anyone may report, and an
admin is directed to a draft advisory instead, which starts in state draft,
with no reporter and no triage step. A report in state triage, the shape the
policy promises to handle, needs an account that is not a collaborator. The
owner found one.

**The report (2026-11-05, 13:29Z).** Filed from that account through the
Security tab: GHSA-6xgw-5wvx-p8xx, "Drill 16.14: drill-app ships
golang-jwt/jwt v5.2.1 (CVE-2025-30204) on every current tag, undecided for
18 days", severity high, package ghcr.io/mm-weber/dhc/drill-app at digest
sha256:cf147012fad2, all three current tags. Its subject is real and of the
shape SECURITY.md names as reportable, a published status the reporter
believes wrong: the finding undecided at 18 of 90 days under a signed,
attested digest re-released on 2026-11-01; three questions, whether the
digest is safe behind an ingress that accepts tokens, why it was
re-released with the finding open, and what the 90 commits the catalogue
to; the last paragraph naming the drill. The pipeline's token cannot read a
report in triage (the single read 403, the triage listing empty), so the
thread's times are the owner's, posted as the maintainer and reported here.

**The handling (13:55Z to 13:59Z).** Acknowledged in the thread at 13:55Z,
26 minutes after filing. Examined against the records: the finding tracked
as #325, first seen 2026-10-18, undecided, 18 of 90 days; the digest's
attested OpenVEX document saying `under_investigation`, the statement
behind the page's word; the admission clause of 2026-10-28 (README "What a
signature means here", SECURITY.md "What a signature does not say"),
saying that a signature means the pipeline built the digest and attested
what it found, releases publishing under the fail-open default with an
undecided finding inside its ceiling attested as such; govulncheck's
symbol-level verdict of 2026-10-18 that `ParseUnverified` is reachable in
the binary, so a deployment parsing untrusted tokens would be exposed, the
image being a fixture never installed by design, its fix applied on
2026-10-28 and reverted on 2026-10-29 to exercise the reopen; the
re-release of 2026-11-01 by the switches drill; the ceiling's end,
2027-01-16, and what follows it. Answered at 13:59Z with that examination,
30 minutes after filing, and closed as a drill at 13:59Z with the closing
note: nothing published, the finding keeping its tracked status. The owner
asked whether to publish the advisory instead; no: SECURITY.md reserves a
published advisory for a revoked digest, a wrong published status or a
compromised input, none of which the examination found, and the first
published advisory is task 16.12's, for a revoked digest through the
runbook. Confidential comments were not used: the answer is for the
reporter.

**What the drill found.** The policy's channel accepts a report from anyone
but its own maintainer, so it cannot be exercised from inside; its daily
evidence is the enabled flag (Req 9.3), and a report from outside is the
only way to see the receiving half, which is why this entry records one.
The pipeline's token sees nothing of a report in triage, so the handling's
record rests on the maintainer's word and the thread, as the track's risk
table said it might. The examination took thirty minutes because every
fact it needed was already written down: the issue, the attested document,
the log entries of 16.2, 16.6, 16.7 and 16.13, and the admission clause. No
response window is promised; the numbers are recorded as numbers.

## 2026-11-05: the drill digest withdrawn, the posture step red by name, the runbook executed as written (task 16.12)

*Image: drill-app. Task 16.12, conductor track `revocation_20261105`
(#371, squash 62918cf). A revocation is the decision that a published
digest must not be pulled any more (register row M14); the record,
`triage/revocations.yaml`, drives the mechanics (Req 9.5 to 9.7), and the
advisory is a repository security advisory (Req 9.4). The record was empty
and no advisory had been published. This entry records the first entry,
the first refusal of the posture step, the first withdrawal and the first
advisory, all on the drill definition's current digest,
sha256:cf147012fad2, the one the switches drill published on 2026-11-01
and the private report of 16.14 named. By the owner's rule of 2026-11-03
the runs are dispatched, each a release of attestations (register row
M17); one scheduled run fell inside the window as well.*

**What the schema decided.** The record admits two shapes, `replaced`,
which needs the replacement digest, and `withdrawn`, and no shape for an
entry whose move has not happened. The runbook's Move A publishes the
replacement through the release path, and the release that produces it
moves the definition's three tags in the same run, so a `replaced` entry
can only ever name a digest no tag references: Move A cannot show Req 9.7.
Move B2, a tombstone, is not built. The one entry that can be recorded
while the tags still reference the digest is a withdrawal, Move B1, which
the task text names as well; the drill took it, with the advisory drafted
first because the entry's `advisory` field requires its URL.

**The advisory and the entry (2026-11-05).** The owner drafted the
advisory GHSA-mxcv-w9jx-vj6j on this repository: the affected package
`ghcr.io/mm-weber/dhc/drill-app`, the affected version the digest, the
patched version "withdrawn", the description the reason, a draft. #374
(merged 23:32:28Z, squash 77c435e) added the entry: image, digest, reason
`drill: task 16.12 executes the revocation runbook on the drill fixture;
nothing was compromised`, `replacement: none`, `withdrawal:
delete-version`, the advisory's URL, the date; validate's schema check
(Req 9.6) green; rehearsed before the merge against an enumeration
carrying the three tags, the posture script refused each by name and
exited 1. Merged while the tags 0.1.0-alpine3.23, 0.1-alpine3.23 and
0-alpine3.23 still referenced the digest, on purpose.

**The tag reported (2026-11-05, 23:32Z to 23:53Z; 2026-11-06, 14:23Z to
14:41Z).** The dispatched rescan 42130207670 (23:32:58Z) failed at step
30, "posture invariants (Req 9.3, 9.7, 9.9)", with one line per tag:
`ghcr.io/mm-weber/dhc/drill-app:0.1.0-alpine3.23 references revoked digest
sha256:cf147012fad2c088997e4142b5c21abc386a716501f6440efb05efb0d0a8792f as
its index (revoked 2026-11-05,
https://github.com/mm-weber/dhc-pipeline/security/advisories/GHSA-mxcv-w9jx-vj6j);
the tag must move or the version go (Req 9.7)`, and the same for
0.1-alpine3.23 and 0-alpine3.23; the rescan job ended red at 23:52:52Z and
every step after the scan had run, the status issue published with
`revocations: 1 (Req 9.5), listed below` and the entry's row, the page
deployed with its read-back green (D1). Each line appears twice in the
check's annotations: the run reads the record twice, once for the status
data and once in the posture step. The scheduled rescan of 2026-11-06
(42233459314, 14:23:17Z) failed the same way with the same three lines:
the design's "fails daily while any catalogue tag still references a
recorded digest", seen on the scheduler's own run. Req 9.7, first time
live, twice.

**The withdrawal (2026-11-07, 10:07Z).** The owner deleted the package
version carrying the digest in the package's web page, the version whose
tags were the three above, the catalogue's one deliberate exception to "nothing
is deleted" (runbook, Move B1). Read after it: no catalogue tag on
drill-app, the digest answering 404 by digest, and 72 manifests left under
cosign's `sha256-<digest>.sig` and `.att` tags, the signatures and
attestations of the digests and platform manifests the definition ever
published, this one's among them: the runbook names only the version, and the signature and
attestation manifests of a deleted digest outlive it. The dispatched
rescan 42362729195 (10:09:16Z) passed the posture step, `1 recorded, 0
referenced by a catalogue tag`, the run green, the status issue listing
the entry under `revocations: 1`, the page saying of drill-app `declared,
no digest today: 0-alpine3.23, 0.1-alpine3.23, 0.1.0-alpine3.23`, and the
finding CVE-2025-30204 still listed undecided at 20 of 90 days, carried
from the previous data (Req 6.46) against a digest nobody can pull any
more; the issue itself, #325, that run had closed at 10:21:26Z, graded
`resolved:fixed` on other images' SBOMs (the grade's defect, read on
2026-11-08 and recorded in the retirement entry), and the scheduled rescan
of 13:29Z reopened it on the republished digest. Today's scheduled rebuild had not run; under on-change it
republishes the definition on a new digest with its tags the day it does,
which is why the retirement (task 16.16) follows at once. The scheduled
build of 2026-11-06 (42218250310) failed in cert-manager-webhook's local
rebuild on a buildx layer write, unrelated to the drill and read on its
own.

**The advisory's state.** Published by the owner on 2026-11-07 at 11:59:02Z, once the entry had merged, as the runbook says. It went public with the wrong text: the draft had been saved with the 16.14 report's title, severity and description, and was published so; corrected in place at 13:37:38Z, the id unchanged, to the withdrawal's title (Drill 16.12: ghcr.io/mm-weber/dhc/drill-app at sha256:cf147012fad2 withdrawn, the revocation runbook, Move B1), severity low, the affected version naming the digest and its three tags, and a description saying what was withdrawn and why; the patched-versions field left empty. Ninety-eight minutes in which the repository's one published advisory said the wrong thing, on a drill, which is what a drill is for: the runbook's next edit has the advisory's text read back before it is published.

**What the drill found.** The record has no shape for "revoked, the move
pending", so a replacement release can never be recorded before it moves
the tags, and the posture step's refusal belongs to the half-executed
withdrawal alone; a third shape is a follow-up candidate, not a change
made here. A deleted version leaves its cosign signature and attestation
manifests behind, 72 of them on this definition; the runbook's next edit
names them. An active definition with nothing published is a state the
page has words for, "declared, no digest today", while the status keeps
the withdrawn digest's finding and its clock, which only a decision or
the retirement ends. And a withdrawn definition comes back at the next
scheduled rebuild unless it is retired or deactivated: a withdrawal is two
moves, the version's and the definition's, and the runbook says only the
first.

## 2026-11-07: the drill definition retired, the drill program closed (task 16.16)

*Image: drill-app. Task 16.16, conductor track `retirement_20261107`
(#377, squash ea59ee1). The drill definition joined the catalogue on
2026-10-18 to carry two findings on purpose (task 16.2) and was the
fixture of every live drill since: the KEV tier (16.3), the lapse (16.4),
the ceiling (16.5), the fix (16.6), the regression (16.7), the fail-closed
gate (16.9), the active-set entry (16.11), the switches (16.13), the
private report (16.14), the authenticity mismatch (16.10) and the
withdrawal (16.12), with the KEV outage (16.8) and the deliberate
violations (16.15) around it. Fourteen drills done, every ledger row that
waited for one exercised, this entry retires the fixture at level 2 of the
retirement table (track `retire-grafana_20261019`): the definition leaves
the catalogue, not only the active set.*

**What leaves (#378).** The active-set line and the proofs entry in
`catalogue-policy.yaml`, the directory `image/drill-app/`, and the lane
`triage/accepted-risk/drill-app.yaml`, empty since task 16.7 and kept for
this day, in one pull request; Req 1.19 is satisfied by the line and the
directory leaving together, the shape the 2026-10-30 drill showed is the
only one validation admits. The probe lint's live-state case moved first:
six active definitions, six chart-proved, none declared, red on the
repository as it stood and green on the removal. The tracking block did
not change, a removed directory needing no ignore glob. Renovate's #346,
the fixture's gorilla/handlers bump, lost its file. The README's and the
manual's definition rows name the fixture retired.

**What stays and what stops.** Nothing published is deleted: every digest
the fixture published stays pullable by digest, its tags where they were
left, its last attestations in place, cosign's signature and attestation
manifests under the package, and the withdrawn digest's entry in
`triage/revocations.yaml`, which nothing is ever removed from. What stops
is the catalogue's daily attention: the enumeration reads repositories
from the definitions, so the fixture's tags are not enumerated, scanned or
re-attested from the first rescan after the merge, a correction of the
task's wording that assumed the scans would continue, which the retirement
table of 2026-10-19 had already noted. The scheduled rebuild of 2026-11-07
(run 42367838163, 11:37Z) had republished the withdrawn definition on
sha256:daeef9400b83 that morning, as the 16.12 entry said it would; it is
the last digest the fixture will publish, and its tags stay on it. The
upstream repository, `mm-weber/drill-app`, was archived by the owner at
08:07:14Z on 2026-11-08, ten minutes after the merge; its tags and commits,
cited by this log, stay readable.

**The first rescan after (2026-11-08).** The dispatched rescan 42461602452 (08:07:54Z to 08:24:04Z) read the registry without the definition: six definitions and grafana's frozen digest examined, no drill-app tag enumerated. The fixture's issue, #325, closed at 08:16:24Z by name, "CVE-2025-30204 appears, reported or suppressed, in no supported digest's attested scan report today", the rule of Req 6.52 doing what the retirement expected; but it closed graded `resolved:fixed`, the SBOM grade having found golang-jwt/jwt/v5 at v5.3.1 in cert-manager-controller's and grafana's platform manifests, images the issue never named, and called that "every occurrence bumped". The grade reads every supported manifest's SBOM, not the issue's own images, and had done the same at 10:21:26Z on 2026-11-07 after the withdrawal, before the scheduled rescan of 13:29Z reopened the issue on the republished digest, an omission of the 16.12 entry corrected there today. Ledger row 6.56 turns to `defect` on that evidence; its fix is a todo item. The posture step printed `revocations: 1 recorded, 0 referenced by a catalogue tag`, the withdrawn digest's entry listed with nothing referencing it, and in the same step `rulesets: unreadable (HTTP Error 403: rate limit exceeded)` and `private vulnerability reporting: unreadable (HTTP Error 403: rate limit exceeded)`: the governance half's two reads refused by GitHub's primary rate limit, which the reader does not wait out by design, the step red by name and no issue filed, the first unreadable governance read, the owner's token reading the flag enabled minutes later; the run was red for that alone. The status issue and the page published without the definition among the catalogue's images and with its three finding rows still carried from the previous data, the HIGH's clock at 21 of 90 days on a digest the catalogue no longer stands behind: the status keeps a retired definition's rows until something drops them, a todo item. The page deployed, its read-back green.

**The record complete.** The ledger reads 149 criteria exercised, two
defects (6.55, the attested reports' empty database fields; 6.56, the
closure grade read on this day's run, below), each with its fix a todo
item, and four unexercised with their reasons (2.26, 3.13, 3.15, 4.9), no
row waiting for a drill. Eight of the fourteen drill entries closed
without a "What the drill found" paragraph; each has one as of this pull
request, written from its own text, so that every drill names what it
found. The authenticity table of SECURITY.md never listed the fixture's
class; it listed the catalogue's images, and the fixture was never one, a
reading recorded here rather than corrected. The drill program's
follow-ups stand in `tasks/todo.md`: the two expiry clocks, the one
ceiling read three ways, a rebuilt digest's restarted statement clock, the
log-only refusals of Req 7.4, the record's missing shape for a revocation
whose move is pending, cosign's manifests outliving a deleted version, and
the runbook's text read back before an advisory is published.

**What the drill found.** A definition that carries findings on purpose
costs what any definition costs, a daily scan, an issue per finding, a
clock, and buys every mechanism's first live run at a known address; the
catalogue treated it as it treats the rest, which is the point. Retiring
it is two moves, the version's and the definition's, and only the second
ends the catalogue's attention; the first, taken alone on 2026-11-07,
lasted until the next rebuild. What the fixture leaves behind is the
record: fourteen entries, each naming what its drill found, and a ledger
with no row that waits. Its last run found two more things: the closure
grade reads SBOMs the issue never named, a defect now on the ledger's row
6.56, and the status carries a retired definition's rows with their clocks
until something drops them.

## 2026-11-09: fix by fetch-phase module bumps, CVE-2026-116587 and CVE-2026-78661, go-jose and x/net in the three cert-manager images (#385)

*Images: cert-manager-controller for go-jose, all three cert-manager images
for x/net. grafana's half of both findings is a repackaged upstream binary
and is decided separately; each issue stays open until every repository on it
is fixed or covered.*

Go JOSE spends unbounded work parsing a JWK that carries an RSA key: HIGH,
EPSS 0.0037 (30th percentile), not in CISA KEV, filed by the rescan on
2026-10-28 as #338 against cert-manager-controller and grafana. The
controller carries the vulnerable code through its own module: v1.21.2's
`cmd/controller/go.mod` pins `github.com/go-jose/go-jose/v4` v4.1.4,
indirect, fixed in v4.1.6 of 2026-10-14, so only a pin move retires it.
Upstream has made that move, master and release-1.21 both pinning v4.1.6
(read 2026-11-09), and no release carries it: v1.21.3's go.mod still pins
v4.1.4, which is why the 1.21.3 bump is no fix lane here.

**Why no bump was ever offered.** Nothing in this repository named go-jose.
The fetch phase's bump steps list the modules a finding made us pin, each
with its `# renovate:` marker (Req 7.6), and the gomod manager sees this
repository's own two modules alone, `test/` and `triage/rescan/`. Renovate
bumps what the repository names, so a transitive module of an upstream built
from source is invisible to it until a step names it, and the vulnerability
alerts it does read are Dependabot's on those two modules, not the scanners'
findings on the images. The marker added with the step makes it tracked from
here on, the way x/net has been since 2026-10-12.

**Decision: fix** (the owner's call, 2026-11-09). The reach order's first
rung, through the lane the 2026-10-12 entry re-established: a `go/bump@v2`
step in the definition's fetch phase, work-dir the cmd submodule the binary
resolves through, `github.com/go-jose/go-jose/v4@v4.1.6` with its marker,
`download: true`, `tidy: true`. Minimal version selection makes the pin a
floor that a later upstream requirement wins over. Exit condition: drop the
step when an upstream release pins v4.1.6 or newer.

**And x/net with it, CVE-2026-78661 (#375).** The two findings blocked each
other. The gate on this pull request's first build, run 42613568925, answered
the go-jose fix with the next uncovered finding, `golang.org/x/net@v0.60.0,
fixed: 0.62.0`: the pin the 2026-10-12 entry set is a floor, and a second
HTTP/2 finding in the same package has moved the fixed version past it.
Renovate had read that and offered v0.62.0 in #270, which was red at the gate
for the opposite reason, nothing covering go-jose. So the x/net pin moves to
v0.62.0 in all three definitions here, the same change #270 proposes, and
#270 is subsumed: Renovate closes it once the marker reads v0.62.0 on main.
The step's name and exit condition name both findings now.

**What it unblocks.** The scan gate on every pull request that builds a
cert-manager image named these findings as the uncovered things in its
aperture (Req 6.1), so Renovate's x/net bump (#270), the build-layer digest
(#349) and the cert-manager 1.21.3 pair (#327, #328) were all red at it. With
both pins moved the gate has nothing left to name on those builds, the
release republishes the three images, and the remaining bumps stand on their
own merits. Neither issue closes yet: grafana carries both findings in a
repackaged upstream binary, which no pin of ours can move, and its half is
decided separately. The stdlib finding of #300 was not named by the gate on
these builds, so a fresh build no longer reports it; what the published
digests carry is read from the next release's reports.

## 2026-11-10: grafana returns to the active set, the fix rung reopened (#388)

*Image: grafana, the frozen 13.1.7 digest sha256:89c5680a868b, inactive since
2026-10-19. The owner's call of 2026-11-10, conductor track
`reactivate-grafana_20261110`: the line goes back into `active_set` by the same
switch that removed it, and nothing more.*

**Why the call changed.** The deactivation did what it was opened to do, which
was to exercise the documented switch live on a real definition, and the
ledger holds that evidence on rows 1.15 and 1.16. What it also did was close
the fix rung on a digest the catalogue keeps enumerating, scanning, clocking
and re-attesting every day. Three undecided HIGH findings accumulated on it
with no treatment left but a bounded acceptance and no exit but a second one,
and the nine transfers of 2026-10-13 lost the build that was to end them. The
evidence for the oldest of the three was prepared for a decision on 2026-11-10
and the measurement moved the question rather than answering it: a released
13.1.x now carries the toolchain that finding needs, so the honest first rung
was no longer closed.

**What was measured.** On the frozen digest, pulled and extracted, and against
upstream's dependency manifests at the relevant tags. The server binary's own
build information reads go1.26.6, `golang.org/x/net` v0.58.0 and
`github.com/go-jose/go-jose/v4` v4.1.4.

| Finding | Needs | Frozen 13.1.7 | Released 13.1.9 |
|---|---|---|---|
| CVE-2026-111943 (#300) | Go 1.26.10 | go1.26.6 | go 1.26.10 |
| the nine transfers of 2026-10-13 | Go 1.26.9, x/net 0.60.0 | go1.26.6, v0.58.0 | go 1.26.10, v0.60.0 |
| the five kin-openapi statements | 0.146.0 | v0.144.0 | v0.151.0 |
| CVE-2026-116587 (#338) | go-jose 4.1.6 | v4.1.4 | v4.1.4 |
| CVE-2026-78661 (#375) | x/net 0.62.0 | v0.58.0 | v0.60.0 |

Upstream's main branch carries Go 1.27.3, x/net v0.62.0 and go-jose v4.1.8, so
the two newest findings have a real exit in a release grafana has not cut yet.
The two bundled plugin binaries, measured at go1.26.7 in the round of
2026-10-13 and built on 2026-09-10 and 2026-09-16, are prebuilt artifacts of
their own repositories: what a 13.1.9 tarball bundles is not measurable from
this environment, whose allowlist does not reach the download host. The gate of
the first bump is that measurement, which is an argument for proposing one.

**What the three findings now wait on.** Nothing is decided here and the
exception file is untouched. CVE-2026-111943 waits on the finding set the first
bump's gate reports, with the fix rung as its first option; its acceptance
proposal of this morning is withdrawn. CVE-2026-116587 and CVE-2026-78661 wait
on a grafana release carrying what upstream's main already has, which makes a
transfer with a dated exit the honest treatment rather than an acceptance. All
three sit inside their ninety-day ceilings, which fall on 2027-01-19,
2027-01-26 and 2027-02-05.

**The nine transfers.** Their planned exit is restored. A 13.1.9 build clears
the stdlib half of all three findings, Go 1.26.10 being past the 1.26.9 wave,
and moves x/net to v0.60.0, the version CVE-2026-78669 names as fixed. What the
two plugin halves carry depends on what that tarball bundles. The re-decision
date stays 2026-12-12, and the 2026-10-19 entry's reading of it, accept because
no build will fix this image, is no longer the only reading available.

**The five not-affected statements.** Each is scoped to 13.1.7-alpine3.23, so a
rebuild at the same version stays inside their scope and the claims keep
matching. A 13.1.9 build makes them moot instead: the module they excuse moves
to v0.151.0, past the 0.146.0 to 0.149.0 the five advisories name as fixed.

**What changes on the merge.** `grafana` returns to `active_set` between
`cert-manager-cainjector` and `valkey` and the comment recording the
deactivation is amended; nothing under `image/grafana/` or `chart/grafana/`
moves. `renovate.json5`'s tracking block is re-rendered with no grafana glob,
so the bot extracts the definition again and `scripts/refresh-grafana.sh`, the
postUpgradeTask of ADR 0002, is what will rewrite the per-build tarball URL and
both per-arch checksums on a bump. The live-state case of
`scripts/lint-probes_test.sh` moves to seven active definitions, seven covered
by four probe registrations and none declared, test-first. The end-to-end
suite's affected-components job reads the active set to know which charts may
run at all, and then selects on a pull request the components whose chart or
whose active definition changed. This change touches neither, so no grafana
suite runs here; the chart is installed again on the first pull request that
moves the definition, which is the bot's bump, and on a dispatch of every
component. `test/e2e/probes_test.go` has kept its `http-health` registration,
an in-cluster request for `/api/health`, throughout.

**What this pull request does not do.** It builds nothing: a pull request's
matrix is derived from changed `image/<name>/image.yaml` paths and from the
images a changed statement names, and this change touches neither, so the scan
gate scans nothing here. It moves no tag and it decides no finding.
`release.fail_closed` is false, so an uncovered finding in a release-time scan
is published as under investigation rather than stalling the release, which is
why the three open findings do not block the return;
`release.publish_policy` is on-change, so the first scheduled rebuild publishes
only if its package set differs from the published digest's.

**What the first active day is expected to show**, named here so it can be
checked rather than assumed: a build run with grafana in its matrix, a package
set three weeks newer than the published digest's, a new digest under
`13-alpine3.23`, `13.1-alpine3.23` and `13.1.7-alpine3.23`, a release-time scan
naming three uncovered findings, a status issue that carries them with their
first-seen dates unchanged, and a daily authenticity re-check that covers the
definition's two tarball origins again, its class being cross-origin-checksum,
dormant since 2026-10-19. The build also runs `scripts/verify-arch-pins.sh`
over the definition again, which fetches both per-arch tarballs and checks the
pinned checksums against the bytes upstream serves. The end-to-end component and the gate's full
finding set arrive with the bump instead, which is the next pull request and
not this one. The track's second pull request reads both and adds the
addendum.

## 2026-11-10: cert-manager 1.21.3, the three statements carried, both fix-lane pins re-checked

*Images: cert-manager-controller, cert-manager-webhook, cert-manager-cainjector.
Renovate proposed the release in #327, which is red at the statement lint
because a statement may only pin a tag its definition publishes. This pull
request carries what a release bump has to carry with it, so #327 is subsumed.*

**What the release brings.** v1.21.3's go.mod, read on 2026-11-10 at the root
and in each of the three cmd submodules: `golang.org/x/crypto` v0.57.0, up from
v0.56.0; `golang.org/x/net` v0.60.0, up from v0.58.0;
`google.golang.org/grpc` v1.83.2, unchanged; `github.com/go-jose/go-jose/v4`
v4.1.4, unchanged. The upstream tag is signed and its commit is
925c22283de556172d48d96a165dc2fa27f7a6ff.

**Both fix-lane steps stay, and the readings say why.** The x/net step's exit
condition is an upstream release pinning v0.62.0 or newer. v1.21.3 pins
v0.60.0, which carries CVE-2026-78669's fix but not CVE-2026-78661's, so the
pin stays at v0.62.0 for the second finding and the step keeps both names. The
go-jose step's exit condition is an upstream release pinning v4.1.6 or newer;
v1.21.3 still pins v4.1.4, so that step stays too. Each definition's comment
now records the 2026-11-10 reading beside the older ones.

**What the refresh got wrong, and what was restored.** The postUpgradeTask
rewrites the version string wherever it appears, including inside sentences
that are history. In all three definitions "from 2026-09-02 until v1.21.2
carried both fixes" became "until v1.21.3", and "v1.21.2's go.mod pins
golang.org/x/net v0.58.0" became "v1.21.3's". Both are false: v1.21.2 is the
release that carried the crypto and grpc fixes, and v1.21.3 pins x/net
v0.60.0, not v0.58.0. The controller's go-jose paragraph was rewritten the same
way, where the replacement happened to be true of v1.21.3. Every one of them is
restored to what was measured when it was written, with today's reading added
rather than substituted. Whether the refresh should leave comment lines alone is
a todo item; it is a tool that edits prose it cannot evaluate.

**The three statements carried.** A product identifier pins the published tag
(Req 6.20), so a release bump moves every statement that names the old one, the
way the 1.21.1 to 1.21.2 carry did on #208. CVE-2026-56854 (x/crypto, document
version 3), CVE-2026-84304 (grpc, document version 3) and CVE-2026-78669
(x/net, document version 2) now scope to 1.21.3-alpine3.23. None was carried
blind: each claim was re-checked against v1.21.3's own go.mod, and each
statement's notes say what was read and when. The crypto and grpc claims hold
because upstream's pins are at or above the fixed versions; the x/net claim
holds twice now, once through upstream's own v0.60.0 and once through the
catalogue's v0.62.0 floor.

**One stale claim corrected while the file was open.** CVE-2026-78669's impact
statement still said the definitions bump the module to v0.60.0. The pin moved
to v0.62.0 on 2026-11-09 and the text had not followed. It names v0.62.0 and
the finding that moved it.

**What the gate is expected to say.** Three builds, amd64 only on a pull
request, each scanned with its statements compiled against the pushed digest of
the throwaway registry: nothing uncovered within the aperture. The release-time
scan after the merge covers both platforms of all three images, and the
`chart/cert-manager/config/values-hardened.yaml` tags follow publication in
Renovate's own pull request, as they did for 1.21.2. The upstream chart pin to
v1.21.3 is #328 and stays separate.

## 2026-11-10: grafana's three findings, one bounded round

*Image: grafana, the digest sha256:a9540c499384 published by the dispatched
build of 2026-11-10 under all three tags. The owner's calls of 2026-11-10,
taken together because the gate names all seven instances at once and because
one re-decision date serves them better than three.*

**Why now, and why this is new.** Deactivation had kept the pull request gate
off this definition: an inactive definition is never built, so its undecided
findings published as under investigation and stopped nothing. Reactivation
(#388) turned the gate back on, and the first change to touch every definition,
the build-layer round, went red on grafana naming seven uncovered findings
within the aperture. From here every pull request that builds this image waits
on these decisions, which is the reactivation's first real cost and the reason
the fix rung was worth reopening.

**What was measured, per binary, on the published digest.** Read from the
attested cosign-vuln predicate of its amd64 manifest sha256:6d5db40a9ddc, and
matched against the gate's own report:

| Binary | CVE-2026-111943 | CVE-2026-78661 | CVE-2026-116587 |
|---|---|---|---|
| `bin/grafana` | stdlib v1.26.6 | x/net v0.58.0 | go-jose v4.1.4 |
| elasticsearch plugin, built 2026-09-16 | stdlib v1.26.7 | x/net v0.58.0 | absent |
| zipkin plugin, built 2026-09-10 | stdlib v1.26.7 | x/net v0.58.0 | absent |

Seven instances, three findings, three binaries. The five kin-openapi findings
do not appear: their statements, scoped to `13.1.7-alpine3.23`, matched the
republished digest and suppressed them, which is the carry-forward working
across a rebuild.

**What the releases carry.** Read the same day from each tag's own go.mod:
13.1.9 and 13.2.5 carry Go 1.26.10 and x/net v0.60.0 with go-jose still v4.1.4;
13.3.0 carries Go 1.27.3, x/net v0.61.0 and go-jose v4.1.6; upstream main
carries x/net v0.62.0 and go-jose v4.1.8. So one finding has a released in-lane
fix, one has a fix only outside the lane, and one has no release at all.

**The lane, stated by the owner.** A new grafana minor is a different image.
This definition tracks 13.1.x and never moves to 13.2.x or 13.3.x; a fix counts
for it only when a 13.1.x release carries it. That is what makes the go-jose
decision an acceptance rather than a deferred bump, and it is worth writing
down because the measurement above would otherwise read as an argument for
13.3.0.

**The seven decisions.** One per binary per finding, because one entry per
binary stops one plugin's upstream covering another's (Req 6.23).

- **CVE-2026-111943, `bin/grafana`: accept**, and the shortest-lived of the
  seven. Remediation is available in this lane: 13.1.9 carries Go 1.26.10 and
  the repackage bump is queued, so the entry covers the interval until that
  bump lands and is retired by it rather than re-decided.
- **CVE-2026-111943, both plugins: transfer**, against the tickets the
  2026-10-13 round already opened on each plugin repository. The ask is the one
  those tickets carry, a rebuild on a fixed toolchain, with the Go floor now
  reading 1.26.10. No grafana release reaches a prebuilt plugin binary without
  rebundling a newer build of it.
- **CVE-2026-116587, `bin/grafana`: accept.** The fix reaches grafana in
  13.3.0, outside this lane by the lane's own definition. The module arrived
  there transitively rather than through a security bump, no 13.1.x release
  carries it, and no upstream ticket asks for a backport, so there is no
  external owner to transfer to. An acceptance with no upstream is the honest
  shape, and if the owner opens a backport request it becomes a transfer.
- **CVE-2026-78661, all three binaries: transfer.** Upstream merged x/net
  v0.62.0 to main on 2026-10-28 (grafana/grafana#136276) and no release carries
  it; the exit is a backport into 13.1.x, which grafana has done for this module
  before, v0.60.0 reaching 13.1.9. The plugin halves transfer to their own
  repositories' tickets, whose x/net floor now reads v0.62.0.

**Why not_affected is written for none of them.** For the toolchain finding the
verify call is reachable in every outbound TLS call, the image's 121-root bundle
trusts four sibling eMudhra roots, and the issuers of five of the eight
distrusted intermediates could not be established from this environment. For
the network finding the plugins do link x/net/http2 only for Framer and hpack,
with none of the server, client or flow-control receivers present, which is the
measurement the 2026-10-13 round took; but a statement scopes by package and
`bin/grafana` carries the same package with the code present (Req 6.19), so the
claim cannot be written for the image. For go-jose the JWK parsing path is
unmeasured in a server that serves JWT and OAuth logins.

**One date.** Every entry expires 2026-12-12, the date the nine transfers of
2026-10-13 already carry, so grafana's whole open set comes due in one sitting.
That sitting is where the lane's end state belongs: with one finding fixable
only outside the lane and two resting on prebuilt binaries nobody here can
rebuild, the question on 2026-12-12 is whether this image keeps its tags or
takes a step down the retirement table.

**What this unblocks.** The build-layer round, #393, can go green with grafana
included once these entries are on main. The 13.1.9 bump follows and retires the
first entry. Neither waits on the other.

## 2026-11-20: SLSA provenance on every release, the evidence of task group 18 (#414, #421, #422, #423, #425, #426)

*Images: all seven. Track slsa-build-l2_20261028, phases 2 to 6, built test-first
on the owner's go per phase between 2026-11-13 and 2026-11-20.*

**What changed for a consumer.** Every release since 2026-11-18 carries, beside
its signature and its SBOM, scan-report and OpenVEX attestations, one SLSA
provenance statement per index and platform manifest. GitHub's provenance
service generates it from the release job's signed identity token, so who
built, from which repository, workflow file, ref and commit, comes from the
platform and from no value the job's own steps write; it is signed under the
release workflow's identity. The README's recipe gained the step that verifies
it: cosign for the signer, then jq for the five expectations the policy file
declares under `verification.provenance`.

**The reads.**

| What | Run or record | Result |
|---|---|---|
| First release with the statement (push) | build 44353893731, 2026-11-18 | all seven images, a provenance layer beside the index and both platform manifests, every other attestation kept, tags after the self-check; hardened-app's statement names the run's own commit 55787b2 |
| First dispatched release | build 44406052456 | the same; event `workflow_dispatch` |
| Kyverno over the released digest | spike 44411812054 on #401 | admitted with the five expectations, index and both platforms; a ref that was not built refused |
| Coverage in the status | rescan 44644239646 | "21 of 21" in the issue and the data; the run red on the posture step's ruleset read, GitHub's anonymous rate limit, fixed since by #424 |
| The rendered `required` rule | spike 44749286832 on #401 | the digest with provenance admitted, hardened-app 0.1.0 (released before) rejected for the missing provenance attestation; under `report` both admitted |
| The `off` position | #425; build 44763409487; rescan 44764641823 | valkey-compat released with every other attestation and no statement; the status said provenance is off |
| Back to `report` | #426; build 44774440142 | valkey-compat released again, the statement back |

**The claim.** `SECURITY.md` claims Build L1, measured against SLSA v1.2, and
names the provenance of L2 grade beside it. The level is claimed only where the
verification policy demands it, and this repository's mode is `report`: its
policy admits an image without provenance, because the digests released before
2026-11-18 carry none and provenance cannot be attested after the fact. The
successor declares `required` from its first release and claims Build L2 from
there (task 12.1); ledger row 2.28 waits for that first daily proof.

**What the work found on the way.** The code review of #414 found ten points,
seven built (among them: a later statement of another kind hid the provenance
statement; a broken bundles file ended in a tool's raw error; a second writer
to the same attestation manifest was not seen; the self-check stopped at the
first failing digest). The test agents found two worse cases than the review
named, both fixed before the merge: a broken line standing before the valid
bundle was skipped in a green run, and a bundle without its log id was stored
with a false one. The rescan's red run of 2026-11-20 was traced to GitHub's
anonymous rate limit, which belongs to the runner's shared address; the
governance read now waits for the reset (#424).

**Carried, nothing to build.** The first scheduled release with the statement
waits for the first day a scheduled rebuild differs from the released digest;
the first scheduled rescan in the mode `report` reads the coverage line on a
schedule; the spike's scratch package `ghcr.io/mm-weber/slsa-spike`, pull
request #401 and its branch are the owner's to remove.

## 2026-11-22: the documentation consolidated, every lane drawn, the evidence of task group 19 (#428, #429, #430, #433, #434, #435)

*Images: none. Track docs-consolidation_20261120, phases 0 to 6, on the owner's
calls of 2026-11-20: Mermaid graphs in the Markdown, working notes in one
archive folder, overlapping documents merged into fewer, the SLSA lane first.*

**What changed for a reader.** The pipeline is drawn in one place,
[docs/lanes.md](../docs/lanes.md): a lane map and a graph for every lane on it,
each step naming the criterion it fulfils and the decision it rests on, each
graph's table naming the workflow step that runs it. The working notes (the
review rounds, the closed todo items, the spike and BuildKit notes) are in
[docs/archive/](../docs/archive/README.md), marked as not current. Two
documents merged into the manual (`concepts.md` and `revocation-runbook.md`)
and a third archived whole (`operating-loop.md`), and values the documents
stated differently are stated once from where each is declared.

**The reads.**

| What | Run or record | Result |
|---|---|---|
| A broken link fails validate (Req 9.20) | #430, validate 44803253992; after the revert 44803406409 | red at the link step alone, naming a missing file and a missing heading; green again |
| Every lane drawn (Req 9.21) | #429, #435 | 31 graphs, each rendered and looked at before its push, each lane held against its workflow by a separate reviewer |

**What the work found on the way.** Drawing the lanes from the code rather
than from the documents found places where the two differ: in the documents
(among them Req 2.5 against `fail-fast: false`, the manual's tag line, the
built-in Renovate managers said to be off) and in the code (among them a
Renovate rule that keeps GitHub Actions bumps from opening, and a published
verify recipe without `pipefail`). None is fixed by this track, which moves
and draws but changes no behaviour; each is listed under the requirements
checked against the code in `tasks/todo.md`, the owner's call of 2026-11-21
for the track that follows.

**Carried, nothing to build.** The comment on line 4 of
`image/valkey-compat/image.yaml` still names `docs/concepts.md`; it is
repointed with that definition's next real change, since editing a
definition republishes its image.

## 2026-11-23: the valkey compat variant re-decided for one month

*Images: valkey-compat (no rebuild: only `chart/valkey/` changes). Register row
M13, Req 4.8.*

**The decision.** The chart keeps deploying `valkey-compat`, the runtime image
plus busybox, because the upstream chart's init container still needs a shell:
measured on chart 1.0.0 (2026-11-13), it is rendered unconditionally from the main
container's image and runs `/scripts/init.sh`. `decided_at` moves to 2026-11-23,
`review_by` from 2026-11-24 to 2026-12-24.

**Why one month.** The exit is upstream: the init container from an image of its
own, agreed by the maintainer on #247 (2026-09-22) and written as
valkey-io/valkey-helm#263. The maintainer held #263 for the 1.0 restructuring
(#272), which merged on 2026-10-20 without it, and #263 now conflicts. The owner
chose a short date so the rebase is made and the maintainer asked to take it
within the month; the next re-decision reads where #263 stands.

**Not changed.** The variant's cost stays as recorded in the chart README: the
deployed valkey has a shell, and busybox's CVEs are scanned and triaged with it.

## 2026-12-02: the six execute-path statements name their evidence kind (F22)

*Images: grafana (no rebuild: only this log changes). Finding F22 of the
requirements check, track requirements-check_20261122, cluster 3.9; the
owner's decision of 2026-12-02, option A: the six entries stay as written, and
this entry names their kinds.*

**What changed.** `scripts/lint-log-anchors.sh` now refuses a
`vulnerable_code_not_in_execute_path` statement whose cited section names no
evidence kind and for which no line of this log names one (Req 6.14). There are
three kinds. `govulncheck`: govulncheck's binary-mode report for the CVE,
read on the shipped binary, finds no reachable vulnerable symbol.
`function-table`: the binary's own tables (the pclntab function and file
table, the symbol table, a disassembly) read with a named instrument show the
vulnerable functions absent or never called. `structural`: an analysis of
what the image runs, its entrypoint against the advisory's affected component,
that holds for every version and measures no binary. Where an entry names
both an instrument and a structural basis, the kind is the instrument: it
says what was measured.

Evidence kind (CVE-2026-100349): function-table

Cited heading: 2026-10-21: not affected: CVE-2026-100349, the grafana server
links no response validator (#287). The pclntab function and file table read
with `debug/gosym`, `go tool nm` and `strings`; script
`triage/upstream/checks/grafana-kin-openapi-symbols.sh`.

> The symbol and file tables are the instrument, and the case is the strong
> one for the third time: an absent package.

Evidence kind (CVE-2026-100351): function-table

Cited heading: 2026-10-21: not affected: CVE-2026-100351, the grafana server
links no request-validation middleware (#274). The same script.

> The symbol table is the instrument, as it was on 2026-10-13, and this time
> it is the stronger case: not a present symbol with an absent caller, but an
> absent package.

Evidence kind (CVE-2026-100352): function-table

Cited heading: 2026-10-23: not affected: CVE-2026-100352, the grafana server
never selects kin-openapi's JSON Schema 2020-12 validator (#275). `go tool
objdump` on the whole server; script
`triage/upstream/checks/grafana-kin-openapi-callers.sh`. That entry also
states a structural basis ("The disassembly and the symbol table are the
instrument, and the basis is structural (Req 6.15)"); the kind names the
instrument, the measurement it rests on.

> Presence is not reachability, and Req 6.14 speaks of a reachable symbol; the
> measurement for this entry is who calls them.

Evidence kind (CVE-2026-100353): function-table

Cited heading: 2026-10-21: not affected: CVE-2026-100353, the grafana server
links no request decoder (#276). The pclntab file table read with
`debug/gosym`.

> The symbol and file tables are the instrument, and the case is the strong
> one again: an absent package.

Evidence kind (CVE-2026-42151): structural

Cited heading: the day heading of 2026-07-26, "2026-07-26 [...] first triage
pass (task 7.3, Req 6.4 / 6.5)". Architectural analysis of the shipped
entrypoint and the advisory's affected component.

> The two `not_affected` statements rest on **architectural** analysis [...]
> not on symbol-level proof.

Evidence kind (CVE-2026-84445): function-table

Cited heading: 2026-09-18: not affected: CVE-2026-84445, no binary in the
grafana image builds an xDS server (#186, #225). A caveat: the evidence is a
symbol-table read (`go tool nm`, 497,941 symbols on the server) and package
paths read with `strings` from the two stripped plugins; no script was
recorded for it. The statement's own note calls its claim structural in the
sense that it holds for every version, but what was measured is the binaries'
tables.

> Measured on the published 13.1.5 binaries (index digest 9228cff90ec4,
> linux/amd64), pulled from ghcr.io and read in place:

## 2026-12-03: the ledger's evidence re-read through GitHub's API (F31)

*Images: none (only this log and `docs/live-evidence.md` change). Finding F31
of the requirements check, track requirements-check_20261122, cluster 3.16; the
owner's decision A of 2026-12-03. Twenty-six ledger rows rest on a run or a
pull request and cited no heading of this log; this entry is the one they cite.
The twelve rows whose evidence is a document cite the seeding entry (LOG
2026-10-08).*

**What was read.** For every run and pull request the 26 rows name, what
GitHub's REST API answered on 2026-12-03: a run's workflow, event, creation
date, head commit, branch and conclusion, its jobs and their steps with their
conclusions; a pull request's title, merge date and merge commit. Rows 5.2 to
5.4 name no run of their own and rely on 5.1's run, now 29928584693 (the seed's
29954368216 was the wrong run, below). Rows 6.29, 6.32
and 7.8 name no run; for them the latest successful runs on main of today are
recorded, with the step that carries the mechanism, as a re-observation dated
today.

**The limit.** Runs, jobs and steps were read through the API, which gives a
step's name and its result and nothing the step printed. The step logs were not
read: the devcontainer's firewall blocks the host that serves them, and for
runs older than GitHub's log retention none could be read anyway. So a line the
ledger quotes from a log (`NOT ADMITTED`, "private vulnerability reporting is
disabled", a kept artifact's name) is not re-observed here, only the result of
the step that prints it. For the six runs of July (30561386824, 29817266076,
29864322196, 29926193911, 29950977951, 29954368216) the API listed the jobs
with no steps at all. Runs 29928584693 and 29928623247 were read by their jobs
only. Artifacts and pull request bodies were not read.

**The reads.**

| Row | Run or pull request | What the API showed |
|---|---|---|
| 1.3 | build 30561386824 | pull_request on `first-triage`, 2026-07-30, head 36ad539, failure; jobs `affected definitions` success, `build grafana` failure, `build hardened-app` success; no steps listed |
| 1.3, 3.9 | build 31181738110 | pull_request on `renovate/grafana-grafana-13.x`, 2026-08-07, head 27144ba, failure; in `build grafana` the step `verify per-arch pinned checksums` failed and every later step was skipped except `upload scan reports` (success) and the job's cleanup steps |
| 1.4, 5.1 (the seed's citation, wrong) | e2e 29954368216 | pull_request on `cve-scan-gate`, 2026-07-22, head 4c42b36, success; job `affected components` success, the matrix job `e2e ${{ matrix.component }}` skipped; no steps listed |
| 1.4, 5.1 to 5.4 | e2e 29928584693 | pull_request on `e2e-workflow-fix`, 2026-07-22 14:26Z; job `e2e hardened-app` success, the first run with that job green; step logs not read |
| 5.1 | e2e 29928623247 | pull_request, 2026-07-22, a minute after 29928584693; job `e2e hardened-app` success |
| 1.4 | validate 47114248057 (today) | push on main, 2026-12-03, head a2af1e3, success; step `runtime account lint (Req 1.4)` success |
| 2.4 | build 29817266076 | push on main, 2026-07-21, head 35e8137, success; `affected definitions` and the four builds (cert-manager-webhook, cert-manager-controller, cert-manager-cainjector, hardened-app) success; no steps listed, so the step `verify package is private` is not seen |
| 2.5 | build 29864322196 | pull_request on `grafana-definition`, 2026-07-21, head 79a2bde, failure; `build grafana` failure; no steps listed |
| 2.5 | build 35447653480 | push on main, 2026-09-19, head 5f279cc, conclusion success; the job list holds every job name twice. In one set `build valkey` and `build valkey-compat` failed at the docker/build-push-action step with every later step skipped, `apply definition-derived tags (Req 2.7, 2.9)` among them, and `build gate` failed; the five other builds of that set succeeded through their tag step. In the other set every job succeeded |
| 2.20 | rescan 33803244102 | workflow_dispatch on main, 2026-09-03, head c691eac, failure; step `invariants (Req 2.21, 2.24, 6.44, 6.51)` failed, the six steps after it skipped, `summary` and `upload rescan artifacts` success |
| 3.11 | #167, #168 | #167 "chore(deps): update helm release cert-manager to v1.21.1", merged 2026-09-08, merge 2ef7240; #168 "chore(deps): update helm release valkey to v0.12.0", merged 2026-09-08, merge 49dc6f9 |
| 4.1 | chart 29950977951; #168 | push on main, 2026-07-22, head a886bfa, success; job `render + policy gate` success; no steps listed. #168 as above |
| 4.4 | #50 | "feat(valkey): hardened chart adaptation, and the compat variant it needs (8.1)", merged 2026-08-12, merge 9a3e187 |
| 5.5 | #246 | "chore(deps): update dependency grafana/grafana to v13.1.7", merged 2026-10-05, merge 5df295d; the row names no run of the e2e gate on it, and none was read |
| 5.6 | e2e 33692479682 | pull_request on `renovate/grafana-grafana-13.1.x`, 2026-09-02, head 72e4f0c, success; in `e2e grafana` the steps `create kind cluster`, `compute upgrade-from on a bump` and `run e2e suite` success, the two diagnostics steps skipped; `e2e gate` success |
| 5.7 | e2e 29926193911 | pull_request on `e2e-workflow-fix`, 2026-07-22, head 96d5481, failure; `affected components` success, `e2e hardened-app` failure; no steps listed |
| 6.17 | validate 31535132029 | pull_request on `renovate/grafana-grafana-13.x`, 2026-08-11, head 819e879, failure; in `yamllint, pin lint, policy tests` the step `VEX product identity lint (Req 6.17-6.21)` failed and the three steps after it were skipped |
| 6.26 | build 37346826858; #246 | pull_request on `renovate/grafana-grafana-13.1.x`, 2026-10-05, head 47547aa, success; in `build grafana` the steps `Trivy scan (VEX + accepted risk)` and the scan gate success; the step list names no separate accepted-risk report step. #246 as above |
| 6.29, 6.32 | rescan 47060256296 (today) | schedule on main, 2026-12-03, head e0ad2f0, success; step `scan every platform manifest of every tag-referenced digest` success, the step in which `rescan.yml` runs `compile-vex.sh` with each digest and `COMPILE_VEX_REPORT`; step `summary`, which renders the Applied and Dropped table, success |
| 6.29, 6.32 | build 47114248333 (today) | push on main, 2026-12-03, head a2af1e3, success; `affected definitions` and `build gate` success, the matrix job `build ${{ matrix.name }}` skipped: this run compiled nothing |
| 6.33 | rescan 37786030952 | schedule on main, 2026-10-08, head b5a3ccd, success; step `summary` success |
| 6.58 | build 34684357895 | schedule on main, 2026-09-12, head c6a0928, success; in all seven builds `scheduled rebuild, local only (Req 2.14)` and `publish-on-change comparator (Req 2.15-2.17)` success; cert-manager-controller and cert-manager-webhook went on through `sign and attest (Req 2.9)` and `apply definition-derived tags (Req 2.7, 2.9)`, success, the other five skipped the release steps |
| 7.3 | #239, #240 | #239 "triage: upstream draft, the valkey chart's standalone Deployment cannot start on their main", merged 2026-10-01, merge 3e39e44; #240 "spec: live drills, every mechanism exercised once on the real catalogue (Req 7.11, Decision 13, task group 16)", merged 2026-10-01, merge 8bee204 |
| 7.8 | validate 47114248057 (today) | push on main, 2026-12-03, head a2af1e3, success; step `verification renderings drift check (Req 7.8, 7.9)` success |
| 9.3, 9.9 | rescan 34220645771 | schedule on main, 2026-09-08, head a2eb8c6, failure; step `posture invariants (Req 9.3, 9.7, 9.9)` failed, `summary` and `upload rescan artifacts` after it success |

**Row 6.17 named the wrong criterion.** Run 31535132029 failed the product
lint, and the step's name covers 6.17 to 6.21, so the step result alone does not
say which criterion refused. The entry "13.1.3, a bump that changes no finding
(#36)" of 2026-08-13 says it: the lint failed the three statements pinned to
`13.1.2-alpine3.23`, a tag 13.1.3 does not publish, under Req 6.20, and row
6.20 already counts this run. The run shows 6.20, not 6.17: no live refusal of a
non-OCI or foreign product is recorded anywhere. Row 6.17's evidence now says
so: the lint ran live on 2026-08-11 and refused under 6.20, and it passes over
the real statements on every validate run (today's 47114248057, step `VEX
product identity lint (Req 6.17, 6.19, 6.20)`). A pass is not a refusal, so
`exercised` overclaimed: the row is now `unexercised`, awaiting a drill pull
request adding one statement for a foreign product, which the VEX product
identity lint must refuse (owner's go).

**The seed cited the wrong e2e run.** Run 29954368216 is green, but its one
e2e job was skipped: it created no kind cluster and asserted nothing. So it does
not show what rows 5.1 to 5.4 and the e2e half of 1.4 cited it for. The first
run whose `e2e hardened-app` job is green is e2e 29928584693 (pull_request on
`e2e-workflow-fix`, 2026-07-22 14:26Z), and 29928623247 a minute later is green
too; e2e 29926193911 earlier that day ran the same job and failed (row 5.7).
The rows now cite 29928584693 and keep their date of 2026-07-22. Its step logs
were not read, so the kind cluster, the Ready wait and the UID and
securityContext assertions are seen as the job's result only. e2e 33692479682
ran the suite green on grafana on 2026-09-02. The count of 703 green
pull-request runs by 2026-09-27 is the seeding audit's (LOG 2026-10-08) and was
not re-read. For 1.4's lint half the read shows that the runtime account lint
step passed, not the UID itself.

**Run 35447653480 published, beside its two failed jobs.** The two valkey
builds that failed skipped every release step, so they published nothing, as
row 2.5 claims of a failed build; but the run did not publish nothing: the five
other builds of the same set went through their tag step, and a second set of
jobs, all green, gives the run its conclusion. Row 2.5 now says the failed
builds, not the run, published nothing.

**Not re-observed, the step result only.** Rows 1.3 and 3.9 give two causes for
the failed checksum step of 31181738110 (a wrong artifact, unfetchable URLs);
which one is in the log. 2.4's count of 37 runs of the private-package step,
2.20's three digests, 5.7's kept artifact, 6.26's twelve entries, the quoted
lines of 9.3 and 9.9, and 7.3's template being followed are log, artifact or
body content and stand as the seed recorded them (LOG 2026-10-08).

## 2026-12-05: cosign v3 re-measured for register row M5

*Images: none (no rebuild: only documents change). Register row M5, ADR 0003
decision 4, ADR 0004. The notes, with every command and its output:
`data/spike-cosign-v3-2026-12-05.md`.*

**Why now.** M5's review date, 2026-10-22, had passed 44 days earlier without
anyone noticing. The register-date lint (the owner's option 3 on finding F92,
2026-12-05) failed on it the day it was written, so the row was re-measured
before its date was moved.

**The method.** ADR 0003's, repeated: a local registry (distribution 3.0.0,
which has no referrers API), key-based signing with a throwaway key pair and
no transparency log, and the published hardened-app 0.1.0 image pushed there
twice. One copy was signed and attested (SPDX SBOM, OpenVEX) with cosign
v3.1.6, the newest v3; the other with v2.6.5, the repository's pin. Then each
consumer read both: Kyverno with `kyverno apply`, one pod per apply as
`scripts/verify-catalogue.sh` does, on the repository's verify policy with a
key attestor in place of keyless; Trivy with `trivy image --vex oci`, the
reading of `scripts/vex-consumer.sh --vex-oci`. Controls: kyverno 1.18.2 and
trivy 0.72.0, the versions of 2026-08-22. Nothing was written to ghcr.io.

**Results per consumer.**
- Trivy 0.76.1 (the pin) reads v3. `--vex oci` finds the v3 OpenVEX
  attestation and applies it: with one not_affected statement,
  CVE-2026-78667 is suppressed and 3 of 4 findings are left, the same as on
  the v2 copy. Trivy 0.72.0 on the same v3 copy still says "No VEX
  attestations found", so the change is Trivy's. Trivy is no longer a
  blocker.
- Kyverno 1.19.2 (the pin) reads v3 only with `type: SigstoreBundle`. The
  repository's policy shape (the default type, Cosign) refuses the v3 copy
  with "no signatures found", as 1.18.2 did, and admits the v2 copy. With
  `type: SigstoreBundle` the v3 copy is admitted (signature, SBOM, OpenVEX),
  a wrong key and a missing provenance attestation are still refused, and the
  v2 copy is refused. A policy holding both entries refuses both copies (the
  entries must all pass), so no single policy admits the v2 digests already
  published and new v3 ones.
- cosign itself: v3.1.6 verifies the v2 copy, and v2.6.5 verifies the v3 copy
  once it has a trusted root. v3.1.6 has no `attest --replace` (absent from
  `attest --help`), which `scripts/reattest.sh` uses to replace the one
  OpenVEX document per digest (ADR 0004).

**Not measured.** Keyless signing with the workflows' real identity and Rekor
(needs OIDC, and the SigstoreBundle keyless path needs TUF, blocked here);
ghcr.io itself (referrers API or fallback tag); multi-arch indexes; Kyverno's
ImageValidatingPolicy; signing one digest with both versions; several OpenVEX
attestations on one v3 digest; grype; cosign v2.6.6, released 2026-12-03.

**The decision.** The owner's, 2026-12-05: stay on cosign v2. Register row
M5's review date becomes 2027-03-01, to re-measure; a move to v3 needs all
three of: cosign v3 has an `attest --replace` equivalent, or re-attestation
is redesigned without it; the admission policy moves to `type:
SigstoreBundle` with a plan for the digests signed with v2; keyless signing
with v3 is measured in CI. The row's reason now carries these results, and
its stale pins are corrected (it named kyverno 1.19.0 and trivy 0.74.0; the
pins are 1.19.2 and 0.76.1). ADR 0003 has a dated note pointing here.

## 2026-12-06: the monthly status issue, its first rollover and its first ordinary day (#477, #480)

*Images: none (no rebuild: only documents change). Live-evidence rows 6.66 and
6.67; low findings F72 and F69 of the requirements check, batch 2.*

**Why now.** Batch 2 of the low findings changed what the daily rescan
publishes (pull requests #476, #477, #480, #481, #483, #484 and #485). Its
ledger rows were written as awaiting their first live run. Since #476 merged,
three rescans have run: the dispatched 47532084365 and the scheduled
47537932892 and 47668952402. None has run since #481, #483, #484 and #485,
which merged on 2026-12-06 after that day's rescan had started. This entry
records what the three showed and what is still awaited. Read on 2026-12-06
through GitHub's API: the rescans' metadata and step results, the build runs
on main since #471 with their jobs and their comparator, sign and tag steps,
the two status issues and their comments. The runs' logs were not read: the
host that serves them is outside the devcontainer's allowlist.

**The rollover: run 47537932892, 2026-12-05, scheduled, on c4b6bef (the merge
of #477), green.**
- Before it there was one status issue, #151, created on 2026-09-06 and
  rewritten in place by the rescans since. Its last body, generated at
  2026-12-05T15:05:22Z by the dispatched run 47532084365, was 88,362
  characters and held 52 findings: 2 undecided, 14 decided, 36 fixed. Its
  data named no month.
- #479, "Catalogue status 2026-12", was created at 16:04:54Z, with the label
  `status`.
- At 16:04:55Z #151 got the comment "Closed at the monthly rollover;
  continued in #479"; it now carries the title "Catalogue status (legacy, to
  2026-12-05)" and was closed at 16:05:00Z.
- The steps "catalogue status, the previously published data (Req 6.46)",
  "catalogue status, the clocks over the supported set (Req 6.46)" and
  "catalogue status, published to the status issue (Req 6.47)" succeeded.

**The first ordinary day: run 47668952402, 2026-12-06, scheduled, on 2192365
(the merge of #480), green.**
- It rewrote the month's issue in place: #479 was updated at 16:11:38Z, its
  data generated at 16:11:37Z and naming that run. No second issue was
  created: two issues carry the label `status`, #479 open and #151 closed.
- #479 holds 16 findings: 2 undecided, 14 decided, 0 fixed. They are the same
  16 rows #151 had open, with the same first seen and decisions; #151's 36
  fixed rows are not in it. Read from the body of 2026-12-06: the body the
  rollover wrote on 2026-12-05 was overwritten and not read. The body is
  45,114 characters. Its data names month 2026-12 and `previous_issue` 151,
  and the body carries the line "Earlier months: #151".
- Each of the seven supported digests reads `attested`, the word per digest
  that #480 added. The record gives that word to a digest re-attested and to
  one found unchanged alike, so it says that none failed and none was
  skipped, not how many were re-attested.

**What this shows.** The legacy step of Req 6.66 ran as specified: the month's
issue created, then the earlier issue commented on, retitled as legacy and
closed, and the month holding the open findings only. The read of Req 6.67 ran
from the month's own issue (2026-12-06) and, on the month's first run, from
the legacy issue #151, the lookup's answer when no earlier month has an issue.
Both runs were on the code of #477 and #480, before the code of #481, #483
and #485.

**Still awaited.**
- The first run of 2027-01 that publishes a status: the read from an earlier
  month's own issue, the line naming two issues, the title of a month's issue
  kept, the removed rows left behind, and a fixed finding that is back on
  that run keeping its first seen.
- The refusals of Req 6.67 (two issues for one month, the month's issue
  closed) have not happened live; `status-issue_test.sh` holds them.
- Rows 4.10, 6.63, 6.64 and 6.65 each wait for their own day: a compat
  decision that cannot be read, a failed re-attestation, a failed scan, and a
  day the lifecycle withholds its reopens while a finding whose cve issue is
  closed is reported.
- Row 6.68 waits for the first rescan after #485.
- Rows 2.33 to 2.36 wait for the first release after #471. None has run: the
  eleven pushes to main from #471's own on selected no definition, the three
  nightly builds (47275080520, 47527141377 and 47658102342) ran the comparator
  for all seven definitions and skipped the tag step, and no build was
  dispatched on main.

## 2026-12-07: a removed repository's finding leaves the status and the page (#485, #487)

*Images: none (no rebuild: only documents change). Live-evidence row 6.68; the
owner's answers of 2026-12-06 in the requirements check (Req 6.66 amended,
Req 6.68 added).*

**Why now.** The first rescan since #481, #483, #484, #485 and #487 merged
ran: 47811230333, dispatched by the owner on 2026-12-07 at 11:33Z on 79f428b
(the merge of #487), green, both jobs; no rescan had run since the scheduled
one of 2026-12-06. The ledger's row 6.68 waited for it. Read the same day
through GitHub's API and from the published site: the run list, the run's
metadata and step results, issue #479 and the page with its data file. The
run's log was not read: the host that serves it is outside the devcontainer's
allowlist.

**Before, the status of 2026-12-06 (run 47668952402).** 16 findings, 2
undecided. drill-app, retired on 2026-11-08 (the date of its removed-list
entry), had CVE-2025-30204 among the open findings: undecided, first seen
2026-10-18, 49 days old against a ceiling of 90. The page showed that row at
the top of its table of findings and, further down, drill-app's digest as
withdrawn in Revocations: the two states the owner called out that day.

**After, the status of 2026-12-07 (issue #479 updated at 11:51:36Z, its data
generated at 11:51:35Z and naming the run).**
- 15 findings: 1 undecided, 14 decided, 0 fixed, none over its ceiling; the
  oldest undecided is 5 days old.
- drill-app's row carries the status `removed` in the data, with no age. In
  the body it is out of the table of open findings and in the folded block
  "removed (1)", whose one row reads: `| drill-app | CVE-2025-30204 | n/a |
  HIGH | 2026-10-18 | n/a | undecided when removed |`.
- The line of earlier months still reads "Earlier months: #151", and the data
  carries `earlier_issues` for the first time, naming #151.
- The page, drawn from that data (its lead names the same time and run),
  names drill-app once, in Revocations, and CVE-2025-30204 in no list and on
  no card. Its data file, metrics.json, keeps the row with the status
  `removed`, as the issue's JSON block does.
- The steps "removed repositories serve no tag (F8; Req 2.32)", the three
  catalogue status steps, the page's deploy and "the served status data is
  this run's (Req 6.62)" succeeded.

**What this shows.** Req 6.68 ran as specified on its first day: the finding
of a repository on the removed list that no definition publishes to is listed
as removed, apart from the open findings, counted in none of the numbers and
shown in no list and on no card of the page. The words of its last column are
#487's.

**Still awaited.** The first run of 2027-01 that publishes a status: the new
month's issue opens without the row (Req 6.66 as amended; row 6.66). Not seen
live: a removed list that cannot be read, and a repository leaving the list
again; tests hold both. In the data of 2026-12-07 each of the seven supported
digests carries `attestation: attested` and `scanned: true`: none failed
and none was skipped, so rows 6.63 and 6.64 still wait for their day.

## 2026-12-08: the policy file's schema refuses a misspelled key by name (task 21.2)

*Images: none (no rebuild: no value of the policy file changes). Live-evidence
row 7.12; conductor track policy-schema_20261207; pull request #494; the
first of the small steps of RFC 0003 that the owner placed in this
repository on 2026-12-07.*

**What changed.** `catalogue-policy.yaml` is held to a schema on every pull
request. Until now each reader refused the keys it reads, so a key no reader
asks for passed in silence, and a misspelled key is such a key: `kev_cieling:
7d` written for `kev_ceiling` changed nothing and failed nothing.
`catalogue-policy.schema.yaml` names every key of the file, and
`scripts/lint-policy-schema.sh` runs yamale with it in validate and turns
each refusal into an error annotation naming the file, the key's dotted path
and Req 7.12. A run that could not judge (a file missing, yamale not on PATH
or failing without a violation) exits 2 and says so.

**The live exercise, on #494 before it merged.**

| What | Commit and run | Result |
|---|---|---|
| The check green on this repository | bdd2b2c, validate 48022642181 | the step "policy file schema (Req 7.12)" and its suite's step green, the run green |
| A misspelled key refused by name | c0e68ff wrote `kev_cieling` for `kev_ceiling`; validate 48024775705 | red at that step alone; two annotations of `catalogue-policy.yaml`: `lint-policy-schema: triage.kev_cieling: Unexpected element (Req 7.12)` and `lint-policy-schema: triage.kev_ceiling: Required field missing (Req 7.12)` |
| The key restored | b34f71c; validate 48024947191 | the step and its suite's step green again; the policy file byte for byte as before the drill |

Two things about those runs, as they happened:

- The job stops at its first failed step. On the drill commit the schema step
  is the sixth, so the 100 steps behind it were skipped and no reader ran on
  the misspelled file. The build, e2e, chart and PR body workflows were green.
- The run on the restoring commit is not green as a whole. It failed 99 steps
  behind the schema step, at "renovate validator signatures": npm's registry
  answered with text that is no JSON in four attempts, and
  `npm-audit-signatures.sh` reported the signatures as not judged (Req 7.5).
  That is no step of this track; the same address answered with its
  attestations when it was read again a few minutes later.

Read through GitHub's API: the runs, the steps of each job and the check
run's annotations. No run's log was read: the host that serves it is outside
the devcontainer's allowlist.

**What only the suite holds.** A value its key does not admit, a missing key
of its own and the three ways a run cannot judge were not induced live. They
are held by `scripts/lint-policy-schema_test.sh`: 10 cases, 57 assertions,
each on a copy of this repository's own policy file with one fault.

**What the build found, beyond its plan.** Each is a row of the track plan's
deviations log, and the pull request puts the first two to the owner.

- Several readers judge no value. `scripts/lint-workflow-policy.sh` holds
  each workflow file equal to its declaration; `scripts/triage-policy.sh`
  prints any feed address and takes any aperture word that has a ceiling.
  Where no reader judges, the schema's rule is its own and says so in a
  comment at its key.
- Faults a reader passes in silence and the schema now names on the pull
  request: `spdxjsn` for `spdxjson` under `verification.required.attestations`
  took the SBOM requirement out of the rendered admission policy without a
  word; `gatting: true` under `consumers` read as gating off; `public:
  true#x` read as `true` by `scripts/release-policy.sh` and as text by YAML.
- yamale 6.1.0, told of a schema that is not there by a relative name,
  searches the parent directories and judges by a file of the same name. The
  script looks for both files itself before yamale runs.
- yamale's parser hands a bare `off` over as a boolean, so a list of the
  three provenance words alone would have refused the position for a fork.
  The schema admits it and the suite holds that.

## 2026-12-08: the declared addresses, a changed feed and a changed log refused by name (task 21.3)

*Images: none (no rebuild: no address changes its value). Live-evidence rows
7.13 and 7.10; conductor track policy-addresses_20261208; pull request #500;
the second of the small steps of RFC 0003 that the owner placed in this
repository on 2026-12-07.*

**What changed.** `catalogue-policy.yaml` says of itself "Every value here is
a fork switch". For five addresses that was not true. The transparency log's
address stood nowhere in the file and twice in code; the EPSS address was
text in `scripts/epss-lookup.sh`; and the four entries of `feeds` were copies
that nothing read. A fork that mirrors the Trivy database edited
`feeds.trivy-db`, both workflows kept pulling from ghcr.io, and nothing
failed. Now:

- `verification.rekor` declares the log. `scripts/render-verification.sh`
  writes it for every attestor of the admission policy, and
  `scripts/reattest.sh` asks it whether a replaced entry is still retained.
  `REATTEST_REKOR` and its default are gone.
- `scripts/epss-lookup.sh` asks `feeds.first-epss`.
- None of the three keeps a default. A policy file without the address ends
  the run with exit 2 and one error line naming the key and Req 7.13, before
  anything is written, attested or asked.
- The two scanner databases stay one line each in the `env:` block of
  `build.yml` and `rescan.yml`, because GitHub reads that block as written.
  Each line is declared under `workflows.<file>.env` as an alias of its feed,
  and `scripts/lint-workflow-policy.sh` fails a pull request where a line
  differs, is not declared, or is set a second time in a job, a step or a
  `run:` text. `GRYPE_DB_UPDATE_URL` is new in both workflows; its value is
  grype's own default.
- The schema names the four feeds and a workflow's `env`.

cosign's own calls are as they were: none names a log.

**The live exercise, on #500 before it merged.**

| What | Commit and run | Result |
|---|---|---|
| The checks green on this repository | d915838, validate 48105805591, build 48105805793 | validate green; the canary build of `hardened-app` green, its step "VEX portability (Req 9.12)", where grype runs with `GRYPE_DB_UPDATE_URL` set, green with no warning that grype gave no record |
| A feed changed in the policy file alone | 35879f5 wrote `mirror.example/aquasecurity/trivy-db:2` at `feeds.trivy-db`; validate 48109160268 | red at the step "workflow schedule + permissions vs policy file (Req 7.10)" alone; one annotation each for `build.yml` and `rescan.yml`: `lint-workflow-policy: build.yml: top-level env variable 'TRIVY_DB_REPOSITORY' differs from its declaration in workflows.build.yml.env: workflow says 'ghcr.io/aquasecurity/trivy-db:2', declared 'mirror.example/aquasecurity/trivy-db:2' (Req 7.10)` |
| The feed restored, the log changed without its rendering | 27308ce wrote `https://rekor.drill.example` at `verification.rekor`; validate 48110855962 | red at the step "verification renderings drift check (Req 7.8, 7.9)" alone; the annotation of `policies/verify-catalogue-images.yaml`: `render-verification: policies/verify-catalogue-images.yaml differs from its rendered form (Req 7.9); edit catalogue-policy.yaml and re-run scripts/render-verification.sh` |
| The log restored | e0c78fa; validate 48112101847 | both steps green again; the tree of this commit is the tree of d915838 |

Three things about those runs, as they happened:

- The job stops at its first failed step. On 35879f5 that is the sixteenth,
  and on 27308ce the fifteenth, so the steps behind were skipped (90 and 91)
  and no suite ran on the drilled file. The build, e2e, chart and PR body
  workflows were green on both commits: the canary build scans with the
  address the workflow file holds, which the drill did not touch.
- The first drill shows why the lint and not the file decides: the declared
  address had moved and both workflows still named the old one. That is the
  fork's forgotten line, refused by name where it used to pass.
- The second drill's address is not the one case 11 of the schema suite
  writes into its copy (`https://rekor.example.org`). With that address in
  the file the case's own edit changes nothing and it fails; seen in the
  local rehearsal, so the drill took another.

Read through GitHub's API: the runs, the steps of each job and the check
run's annotations. No run's log was read: the host that serves it is outside
the devcontainer's allowlist. So grype's part is read from the step's result
and from the absence of the warning the step prints when grype gives no
record, not from grype's own output.

**What has no live run yet.** The EPSS lookup and the re-attestation run on
main only, in the daily rescan. Their reads of the policy file, and the
refusal of a policy file without its address in all three scripts, are held
by the suites: `scripts/epss-lookup_test.sh` (48 assertions),
`scripts/reattest_test.sh` (84), `scripts/render-verification_test.sh` (165).
The first rescan after the merge is the first live run of the two reads. Of
the lint's new rules only a value that differs was refused live: a variable
on one side only and a declared variable set a second time lower down are
held by `scripts/lint-workflow-policy_test.sh` (32 assertions).

**What the build found, beyond its plan.** Each is a row of the track plan's
deviations log, and the pull request puts the first two to the owner.

- The rule against a second place searches a step's `run:` text for the
  variable's name followed by `=`; it does not parse the shell. It finds an
  assignment before a command, an `export` and a line written to
  `$GITHUB_ENV`. It also refuses a comment of that shape, and it does not
  find `read NAME`, `NAME+=` or the environment file's `NAME<<EOF` form. A
  script a step calls is not read.
- The three scripts refuse a missing key and an empty value and do not judge
  the form of a value that is there. The schema holds the form on every pull
  request: `first-epss: 5` fails validate naming `feeds.first-epss`.
- A key without a value is not an empty string to a script that prints what
  the parser hands it: `rekor:` reached `reattest.sh` as the text `None`, and
  the lookup went to `None/api/v1/log/entries`. The read now gives nothing
  for it and the refusal names the key.
- The EPSS lookup's refusal comes before the ids are looked at. A day
  without a CVE id wrote `{"data":[]}` without asking anyone, so a hole in
  the policy file would have waited for the first day with a finding.
- A schema that named the public log as the only value passed the two
  refusals of the first slice; a guard that another `https://` log passes
  closed that. Nothing showed that `trivy-db` and `grype-db` are required,
  since their lines carry the anchors the workflow declarations alias and
  cannot be taken out of a copy; their misspelling shows it.

## 2026-12-10: a definition outside the declared registry namespace refused by name (task 21.4)

*Images: none (no rebuild: no definition's `image:` line and no rendered
policy changes). Live-evidence row 7.15; conductor track
policy-registry_20261209; pull request #507; the third of the small steps
of RFC 0003 that the owner placed in this repository on 2026-12-07.*

**What changed.** `catalogue-policy.yaml` declares where the catalogue
publishes: `verification.registry` is `ghcr.io/mm-weber/dhc`. Each of the
seven definitions names its own repository in its `image:` line, valkey's
as `ghcr.io/mm-weber/dhc/valkey`. Until now only the build compared the
two, in four lines of build.yml's step `meta`, and only for a definition a
pull request rebuilt. Now:

- `scripts/lint-definition-registry.sh` holds every definition's `image:`
  line to the namespace: the namespace, a slash and one or more path
  segments, none empty. Validate runs it over all seven on every pull
  request, and the step `meta` calls it for its one definition in place of
  its four lines, so the rule stands in one place.
- It has three exits: 0 for a verdict, 1 for definitions named, each with
  an error annotation on its file, and 2 when it could not judge (no policy
  file; the key missing, empty or no text; a file that does not parse or
  is no map; no definition to read).
- The schema holds the namespace's own form: a host, with or without a
  port, and path segments, with no scheme, no white space, no empty
  segment and no closing slash.
- The registry's host stays text at the two `ghcr.io` logins and at the e2e
  cluster's pull credentials, the owner's decision of 2026-12-09: the
  logins send GitHub's own token, so the host alone moves nothing.
  Register row M34 names the three places for a move to another registry.

**The live exercise, on #507 before it merged.**

| What | Commit and run | Result |
|---|---|---|
| The checks green on this repository | 848a2b1, validate 48432011482, build 48432011609 | validate green; the canary build of `hardened-app` green at its step `meta`, which now calls the script |
| One definition moved outside the namespace | 1a99634 wrote `ghcr.io/mm-webr/dhc/valkey` as valkey's `image:`; validate 48438541363, build 48438541614 | validate red at the step "every definition inside the declared registry namespace (Req 7.15)" alone, with one annotation of `image/valkey/image.yaml`: `lint-definition-registry: valkey: image 'ghcr.io/mm-webr/dhc/valkey' is outside the declared registry namespace 'ghcr.io/mm-weber/dhc' (catalogue-policy.yaml verification.registry, Req 7.15)`; build red at the job "build valkey", in its step `meta`, with the same line; "build hardened-app" green |
| The line restored | 4efb8c1; validate 48441470287, build 48441470135 | green; the tree of this commit is the tree of 848a2b1 |

Three things about those runs, as they happened:

- The validate job stops at its first failed step. On 1a99634 that is the
  seventh, so the 101 steps behind it were skipped and no suite ran on the
  drilled file. The e2e, chart and PR body workflows were green.
- The changed definition started its own build job, beside the canary
  build that a change to build.yml starts. That job stopped in its step
  `meta`, after the checkout and the login to dhi.io and before the
  checksums, the build and any push. "build gate" was red because a build
  job failed.
- The drill was rehearsed locally first, validate's steps in order on the
  drilled tree. The new step was the first red one but for the yamllint
  step, whose package install with `--require-hashes` does not run in the
  devcontainer; `yamllint .` itself was green there.

Read through GitHub's API: the runs, the steps of each job and the check
run's annotations. No run's log was read: the host that serves it is outside
the devcontainer's allowlist.

**What only the suites hold.** A definition without its `image:` line, a
name given to the script with no definition behind it, and the ways a run
cannot judge were not induced live. They are held by
`scripts/lint-definition-registry_test.sh`: 8 cases, 25 assertions, each in
a sandbox of three definitions under `ghcr.io/acme/dhc`. The namespace's
own form is held by case 14 of `scripts/lint-policy-schema_test.sh`: four
forms refused, one with a port passed.

**What the build found, beyond its plan.** Each is a row of the track
plan's deviations log. The first two were closed by their own failing case
and fix.

- The first rule asked for anything not empty behind the namespace's
  slash, so `ghcr.io/acme/dhc//beta` and `ghcr.io/acme/dhc/beta/` passed.
  The rule is now one or more segments, none empty; a nested name such as
  `ghcr.io/acme/dhc/team/beta` passes.
- `registry:` written with no value reached the script as the text `None`,
  and every definition was named outside it with exit 1. A policy file that
  does not parse, one that is no map, and a key whose value is a list, a
  map or a number ended the same way or in a Python trace. Exit 1 means
  definitions named, and the build calls the script where the schema lint
  does not run, so each is now exit 2 with its own line.
- Two shapes of the name argument are left as they are: an empty name
  judges every definition, and a name is not checked to be one path
  segment. The one caller passes `matrix.name`, a directory under `image/`
  that the job "affected definitions" listed. The pull request put this
  to the owner, who chose on 2026-12-10 to leave it as it is.

## 2026-12-10: each job's runner held to the declared one, refused by name (task 21.5)

*Images: none (no rebuild: no workflow file and no definition changes).
Live-evidence row 7.10; conductor track policy-runs-on_20261210; pull
request #513; the fourth of the small steps of RFC 0003 that the owner
placed in this repository on 2026-12-07, built as the owner's option B of
2026-12-10 on #510.*

**What changed.** Each of the fourteen jobs in seven workflow files names
the machine it runs on in a `runs-on:` line that GitHub reads as written:
thirteen say `ubuntu-latest`, e2e.yml's job `e2e` says `ubuntu-24.04`,
pinned on 2026-11-02 for kind issue 3795. Until now no file declared them
and nothing compared them. Now:

- `catalogue-policy.yaml` declares `runner: ubuntu-latest`, the runner of
  every job, and under `workflows.e2e.yml.jobs.e2e` the one exception,
  `runs-on: ubuntu-24.04`, with the pin's reason.
- `scripts/lint-workflow-policy.sh`, validate's step "workflow schedule +
  permissions vs policy file (Req 7.10)", holds every job's `runs-on` to
  its entry's `runs-on` where it has one and to `runner` otherwise,
  compared as parsed YAML, and names each job that differs.
- It also refuses an entry for a job the workflow does not carry, an entry
  that declares nothing, a job with neither `runs-on` nor `uses:`, a runner
  declared for a job that calls a reusable workflow, a permissions block
  (an empty one too) on a job whose entry names none, and, once at the
  policy file, a policy file without `runner`. A job that calls a reusable
  workflow is passed over: it has no runner of its own.
- The schema requires `runner` in one of GitHub's three forms (one label, a
  list of labels, a group with its labels), and a job's entry may hold a
  runner, permissions or both.

No workflow file changed: every job runs where it ran.

**The live exercise, on #513 before it merged.**

| What | Commit and run | Result |
|---|---|---|
| The checks green on this repository | 74c3906; validate 48641558967 | green |
| The runner moved in the policy file alone | 6a2d6fd wrote `runner: [self-hosted, linux]`; validate 48643706167 | red at the step "workflow schedule + permissions vs policy file (Req 7.10)" alone, ten annotations, one per job, of this shape: `lint-workflow-policy: chart.yml: job 'gate' runs-on differs from the top-level runner in catalogue-policy.yaml: workflow says 'ubuntu-latest', declared ['self-hosted', 'linux'] (Req 7.10)`; e2e.yml's job `e2e`, on its own entry, not among them |
| The line restored | 5a1bbdc; validate 48643965197 | green; the policy file is the file of 74c3906 |

Three things about those runs, as they happened:

- Thirteen jobs differ, and the run shows ten. GitHub keeps ten error
  annotations of one step, and the three missing are validate.yml's
  `conventions`, `go-unit` and `go-rescan`, which the local rehearsal of
  the same commit printed with the other ten and the count "13 declaration
  mismatch(es)". The step's log holds all thirteen; it was not read, as the
  host that serves it is outside the devcontainer's allowlist. The manual's
  troubleshooting row says to read the log when the annotations stop at ten.
- The validate job stops at its first failed step, the seventeenth of its
  list, so the 91 steps behind it were skipped. The build, e2e, chart and
  PR body workflows were green on all three commits: no job ran anywhere
  else, since no workflow line changed.
- The same check run carries twenty warnings of the accepted-risk lint, the
  grafana entries that lapse on 2026-12-12. They are another track's and do
  not fail the run before that day.

Read through GitHub's API: the runs, the steps of each job and the check
run's annotations.

**What only the suites hold.** A job that differs from its own entry, an
entry left behind, an empty entry, a policy file without `runner`, a job
without a runner, a runner declared for a reusable-workflow job and an empty
permissions block were not induced live. They are held by
`scripts/lint-workflow-policy_test.sh` cases 15 to 20, 50 assertions in all
with the earlier cases, each in a sandbox of three workflows. The runner's
form is held by case 15 of `scripts/lint-policy-schema_test.sh`.

**What the build found, beyond its plan.** Each is a row of the track
plan's deviations log, closed by its own failing case and fix or added to
a slice's case.

- GitHub's own example of a group writes `labels` as one bare label; the
  first schema asked for a list and refused it.
- `permissions: {}` on a job whose entry names no permissions passed: the
  lint read the empty block and the missing declaration as equal, where
  GitHub reads `{}` as no permissions at all.
- The schema cannot ask for at least one of two keys, so it admits an
  empty entry, `{}`; the lint names it.
- A runner declared for a job that calls a reusable workflow was never
  compared; the lint names it.

**What follows.** A Renovate pull request that moves e2e's `ubuntu-24.04`
now fails validate naming the job until the policy file's entry moves
with it: the pin is held on purpose, so such a bump is a reviewed change
either way.

## 2026-12-10: grafana 13.1.11, the sixteen exceptions retired as fixed, the two tempo statements carried

**The owner's call of 2026-12-10:** option A for grafana, the bump to 13.1.11
(Renovate's #397), and the findings looked into after the update. All sixteen
exceptions in `triage/accepted-risk/grafana.yaml` carried `expired_at`
2026-12-12, so from that day the exception lint would fail every pull request
(measured on 2026-12-10: `DHC_TODAY=2026-12-12`, sixteen errors).

**Measured on 2026-12-10, on the release itself.** The amd64 tarball the
definition pins, `grafana_13.1.11_45404014012_linux_amd64.tar.gz`, downloaded
from dl.grafana.com: its sha256 is the pinned `e8823afc…`, and both per-build
sidecars, amd64 and arm64, carry the two pinned values. Trivy 0.77.0 (the pin)
scanned the extracted tree offline, in a container without network, at
severity HIGH and CRITICAL, with no ignore file and no configuration file,
against the database of 2026-12-10 19:09Z:

| Binary | Go | Findings (HIGH, CRITICAL) |
|---|---|---|
| `bin/grafana` | go1.26.11 | CVE-2026-137181 (`github.com/openfga/openfga` v1.18.3, fixed 1.23.0); CVE-2026-21728 and CVE-2026-28377 (`github.com/grafana/tempo` v1.5.1-0.20260427112133-525d1bab07e0) |
| `data/plugins-bundled/zipkin/gpx_grafana-zipkin-datasource_linux_amd64` | go1.27.3 | none |
| `data/plugins-bundled/elasticsearch/gpx_grafana_elasticsearch_datasource_linux_amd64` | go1.27.3 | none |

The pull request gate on Renovate's #397 (2026-12-10 19:34Z, with the sixteen
exceptions still live) named the same three as uncovered, and nothing else.

**The sixteen exceptions, retired as fixed.** None of their six CVEs
(CVE-2026-78667, -97031, -78669, -111943, -116587, -78661) is reported in any
binary of 13.1.11: the server is on go1.26.11 with `golang.org/x/net` v0.62.0
and `github.com/go-jose/go-jose/v4` v4.1.6, both plugins on go1.27.3 with
`golang.org/x/net` v0.62.0, each read from the binary's build information.
The transfers waited on exactly these upstream releases, and the two accepts
on a fix 13.1.x did not carry until now. Each would suppress nothing on a
13.1.11 build, so the file is removed whole; an image without a file has no
exception, the normal state. The rescan closes their cve issues on the
attested evidence once 13.1.11 is released.

**The two tempo statements, carried.** `bin/grafana` of 13.1.11 carries
`github.com/grafana/tempo` at `v1.5.1-0.20260427112133-525d1bab07e0`, with
no replacement, the commit 13.1.1 to 13.1.7 pinned. So the commit-ancestry
argument of 2026-08-05 holds unchanged, and each of
`vex/CVE-2026-21728.openvex.json` and `vex/CVE-2026-28377.openvex.json` gains
one `fixed` claim at `13.1.11-alpine3.23` with its own timestamp,
2026-12-10T23:00:00Z, the document's version going to 2. The claims at
`13.1.7-alpine3.23` stay as they are (Req 6.22). Compiled for a 13.1.11
build, the document carries both `fixed` statements and the two versionless
`not_affected` ones (CVE-2026-42151, CVE-2026-84445).

**Not decided here: CVE-2026-137181** (#460, `github.com/openfga/openfga`
v1.18.3 in `bin/grafana`, fixed in 1.23.0, first seen 2026-12-02 on 13.1.7).
The pull request's gate stays red on it until the owner decides it.

## 2026-12-11: CVE-2026-137181, openfga in grafana's server, transferred to Grafana (#460)

**The owner's call of 2026-12-11:** option 1, a transfer with an expiry, and an
issue on Grafana's tracker asking for what the transfer waits on. None existed:
no issue or pull request of grafana/grafana named the CVE, its advisory or
openfga v1.23.0 for a release line. The owner opened grafana/grafana#140218
that day ("Dependencies: backport openfga v1.23.0 (CVE-2026-137181) to the
13.1.x release line"), and the exception names it.

**The finding.** GHSA-637h-v79h-mvqf: openfga from 1.10.3 to before 1.23.0 can
answer Check, BatchCheck and, with its pipeline off, ListObjects wrongly when a
request reaches its deadline or a cancelled check is cached, for models using
`and`, `or` or `but not`. Grafana 13.1.11 pins openfga v1.18.3 (its
`bin/grafana`, read with `go version -m` on 2026-12-10). The pull request
gate of 13.1.11 (#514, 2026-12-10) names it as the one uncovered finding.

**Measured on the 13.1.11 amd64 release tarball (2026-12-10).** The fix is
openfga commit 9b420733. Every function it changes is in `bin/grafana`'s
symbol table, read with `go tool nm`: in `internal/graph`, `union`,
`intersection`, `fastPathUnion`, `fastPathIntersection`,
`fastPathDifference`, `(*LocalChecker).profiledCheckHandler`,
`(*LocalChecker).recursiveFastPath`, `(*LocalChecker).weight2` and
`(*CachedCheckResolver).ResolveCheck`; in `internal/check`,
`(*Resolver).executeStrategy`; in `internal/iterator`, `(*channelIterator).Next`
and `.Head`, `(*Stream).Next`, `.Head`, `.Drain`, `.SkipToTargetObject`
and `.fetchSource`. That is seventeen of seventeen, beside
`pkg/server.NewServerWithOpts` and `(*Server).Check`. Grafana starts that
server behind the feature toggle `zanzana` ("Use openFGA as authorization
engine", experimental, default `false`, hidden from the docs:
`pkg/services/featuremgmt/registry.go` at v13.1.11). The code is present and
runs whenever an operator turns the toggle on, so a not_affected statement is
forbidden (Req 6.14): for an operator who sets
`GF_FEATURE_TOGGLES_ENABLE=zanzana` it would be false.

**Where the fix is.** grafana/grafana#139301 moved main to openfga v1.23.0
(merged 2026-12-01, milestone 13.4.x, no backport label). `go.mod` pins
v1.18.3 at v13.1.11, v13.1.12 (released 2026-12-08), v13.2.8 and v13.3.3, and
v1.23.0 at v13.4.0. Earlier openfga updates did reach the 13.1 line
(#127664, v1.18.0; #133327, v1.18.3), which is what the issue asks for again.

**The decision.** `triage/accepted-risk/grafana.yaml` holds one entry again:
CVE-2026-137181 on `usr/share/grafana/bin/grafana`, treatment `transfer`,
issue grafana/grafana#140218, decided 2026-12-11, `expired_at` 2027-02-08,
sixty days of the ninety the policy allows a HIGH (the length of the transfers
of 2026-10-13). It is published in the image's OpenVEX document as
`affected` with its statement (Req 6.8), so an operator who enables the
toggle reads that the code is there and why it stays. Exit: the Renovate pull
request of a 13.1.x release carrying openfga v1.23.0 or later drops the
entry; without one, it is decided again by 2027-02-08. The issue's other
options, put to the owner the same day: an accept (the same entry with the
risk as our own call), the lane moved to 13.4.x (three minor lines skipped,
not measured), or leaving it undecided (the 13.1.11 bump could not merge).

## 2026-12-11: each product's kind and proof of origin declared, and a definition that does not fit refused by name (task 21.6)

*Images: none (no rebuild: no definition and no Renovate rule changes).
Live-evidence row 7.16; conductor track product-record_20261211; pull
request #516; the fifth of the small steps of RFC 0003 in this repository,
built as the owner's option A of 2026-12-11 and the two answers of that day
on #515.*

**What changed.** The software of the seven images arrives one of two ways,
the kinds: built from source from a GitHub tag (cert-manager's three,
hardened-app, valkey's two) or Grafana's finished program from Grafana's own
site (grafana). Each kind brings its own Renovate rule, its own daily origin
check and its own merge rule, and until now the kind was written nowhere:
`scripts/lint-pins.sh` guessed it from the source address and accepts a git
source on any host. That is how, before ADR 0002, grafana's pin sat at
13.0.4 while 13.1.1 shipped: its address matched no Renovate rule. Now:

- `catalogue-policy.yaml` declares one record per active definition under
  `products`, its kind (compile-from-source or tarball-repackage, the
  manual's archetype words) and its proof of origin (signed-tag,
  signed-commit or cross-origin-checksum). The update track stays in
  `renovate.json5`, and each definition's `# authenticity:` comment stays
  beside its source, held equal to the record.
- `scripts/lint-products.sh`, validate's step "every active definition held
  to its product record (Req 7.16)", names a definition whose record is
  missing or left after a deactivation, whose record names a word it does
  not know, whose source its kind's Renovate rule does not read (by the
  address's shape, by the way its `url:` line is written, or no source at
  all), whose proof its kind does not admit, or whose comment states
  another proof. Each kind's pattern is the match string of its Renovate
  rule, `renovate.json5:84` and `:124`. It has three exits, and reads
  everything before its first verdict.
- A deactivation comments the record out where it stands, with the date and
  the pull request, so it can be compared when the definition returns
  (CONVENTIONS, the manual, register row M32).

**The live exercise, on #516 before it merged.**

| What | Commit and run | Result |
|---|---|---|
| The checks green on this repository | c4c61e1; validate 48699088980 | green |
| valkey's record given the wrong kind in the policy file alone | a8e370f wrote `valkey: {kind: tarball-repackage, origin_proof: signed-commit}`; validate 48701124446 | red at the step "every active definition held to its product record (Req 7.16)" alone, two annotations of `image/valkey/image.yaml`: its source `git+https://github.com/valkey-io/valkey.git#9.2.1` does not fit tarball-repackage, and tarball-repackage does not admit `signed-commit`; build, e2e and chart green |
| The record restored | 87b75e4; validate 48701264319 | green; the policy file is that of c4c61e1 |

Two things about those runs, as they happened:

- The validate job stops at its first failed step, the eighth, so the 102
  steps behind it were skipped. No definition changed, so no build job
  built anything.
- The drill was rehearsed locally first on the same commit: the schema lint
  green, the new lint the same two lines.

Read through GitHub's API: the runs, the steps of each job and the check
run's annotations.

**What only the suites hold.** A record missing, a record left for a
definition outside the active set, a word the lint does not know, a git
source on gitlab.com, a second vendor's tarball, a second source behind a
fitting one, grafana's address in quotes, no source at all, a stated proof
other than the record's or none, and the eight causes of exit 2 were not
induced live. They are held by `scripts/lint-products_test.sh`: 9 cases,
25 assertions, each in a sandbox of three definitions, one of each kind and
one with each git proof. The record's form is held by case 16 of
`scripts/lint-policy-schema_test.sh`.

**What the build found, beyond its plan.** Each is a row of the track
plan's deviations log, closed by its own failing case and fix.

- Renovate reads the file's text, and the grafana rule takes no quote,
  while the parsed YAML drops one: a grafana address in quotes was read by
  no rule and no update script, and the first source check passed it.
- A definition whose files list is empty has no source, so "every source
  fits its kind" held over nothing.
- The active set's reader refused in its own words; the lint now says it in
  its own line, one shape of exit 2.

**Also read, for task 21.4.** The scheduled build 48638409230 on main
(45ad1c5, started 2026-12-10 at 20:18 UTC, hours after its 04:47 slot)
built all seven definitions, each job green at its step `meta`, which since
#507 calls `scripts/lint-definition-registry.sh` for its definition: the
first run of that call on main. Noted in row 7.15.

## 2026-12-11: six digests not re-attested, grafana's rows held from the day before (run 48740732431)

**What happened.** Sigstore's transparency log failed attestation uploads
(`POST https://rekor.sigstore.dev/api/v1/log/entries giving up after 4
attempt(s)`). The re-attestation tries a write up to three times, 15 seconds
apart; a digest whose write fails three times fails by name. The four
scheduled rescans before it, 2026-12-07 to 2026-12-10, carry no such retry
among their annotations, and `scripts/reattest.sh`, `rescan.yml` and the
cosign pin are the same at the last of them (05e9a82) and here (afbfec0).

| Attempt, started | Re-attestation | Status and page |
| --- | --- | --- |
| 1, 07:58 UTC | six digests failed, 53 writes tried again; grafana 13.1.11 (`b6974949418c`) at `openvex attestation`; one close withheld | status generated 08:44:50Z, page deployed; grafana's fifteen rows held |
| 2, 10:10 UTC | five digests failed, 13.1.11 at `scan report attestation`; one close withheld | status generated 10:47:59Z, the same fifteen rows held; page deployment failed |
| 3, 19:56 UTC | none failed; #460 closed at 20:12:56Z, `resolved:accepted` | status generated 20:23:00Z: twelve rows fixed 2026-12-11, three decided; page deployment failed |

The scheduled run 48899929318 of that night was green throughout and
deployed the page (status generated 2026-12-12T00:04:47Z).

**Req 6.63, live for the first time.** With a supported digest not
re-attested, the status, the issue and the page were built for every
definition, the digest line read `not re-attested today (openvex
attestation)`, its repository wrote no fix date, its rows kept their last
published clocks, and the run was red naming the digests. The fix dates are
right because the third attempt ran before midnight UTC.

**What it showed.** The fifteen rows had been computed on 2026-12-10 on
grafana 13.1.7; #514 released 13.1.11 between the two runs. Twelve of them
are findings 13.1.11 does not carry, and CVE-2026-137181 read undecided
after its transfer. Under the 13.1.11 digest they read as that day's: no
row says it is held. The owner's decision of 2026-12-11, option A: a held
row says since which day and why. Req 6.63 and 6.64 amended, task 24.2
builds it (conductor track held-rows_20261211).

**Also found: a re-run cannot deploy the page.** Both re-runs failed at the
deploy step with `Multiple artifacts named "github-pages" were unexpectedly
found for this workflow run`, the count 2 and then 3: each attempt uploads
one more artifact of that name to the same run. The page kept attempt 1's
data until the scheduled run. The run was red by the deploy step, as Req
6.62 asks. The owner decided on 2026-12-14 to fix it: since #524 each attempt
uploads the page under a name of its own.

Read through GitHub's API: the three attempts, their steps and annotations,
the artifacts of the run and the edit history of the status issue #479,
which keeps each published status.

## 2026-12-14: fix by fetch-phase module bump, CVE-2026-85280, swag/yamlutils in the three cert-manager images (#520)

*Images: cert-manager-controller, cert-manager-webhook, cert-manager-cainjector.*

`yamlutils.YAMLToJSON` walks an aliased YAML node again on every reference, so a
short document with nested aliases can crash the process that converts it: HIGH,
EPSS 0.0056 (48th percentile), not in CISA KEV, filed by the rescan on
2026-12-12 as #520 against all three images. v1.21.3's go.mod pins
`github.com/go-openapi/swag/yamlutils` v0.26.0, indirect, in each of the three
cmd submodules; the fix is in v0.27.1 (GHSA-hwp8-w8pv-xq8f).

**The released programs do not contain the function.** Measured on 2026-12-14 on
the six binaries of the 1.21.3-alpine3.23 release, with the reader of
`data/go-function-presence-2026-12-11.md` (branch `f67-spike`), offline:

| Image | amd64 | arm64 |
|---|---|---|
| controller | `sha256:e39405e61ce6ad81783ece7ca4cdfa9b80b649e2c6aecee278f17762af7c5194` | `sha256:9436e303b053d584d7491b2d96b4465162646ee260b3ec07264af92acb5615e0` |
| webhook | `sha256:1b2aa1e806d7cb8b867542bcea53b5e0ae08705ad865999cd27be9451a149ae8` | `sha256:807cb5e934beda85672a60db0a8d2e3e46316efe2ccd25ae3536252449e895b3` |
| cainjector | `sha256:fc0a19c617fefb3559c4bd270893db17186c3d2b039795e45e98115f7106a171` | `sha256:54012884824370018b3de1c1656ea44b22081a24392a9ae1ca9fabcad84462b4` |

Absent from all six, as a copy of its own and as an inlined one: `YAMLToJSON`,
six functions behind it, `BytesToYAMLDoc`, the package's two map methods, and
the callers `swag.YAMLToJSON`, `swag.BytesToYAMLDoc`, `loading.YAMLDoc` and
`loading.YAMLData`. The package's path stands in the module list and nowhere
else in the six files, so no other function of it is there either. Found in
all six, so the reading does see both kinds: `runtime.main` as a copy of its own,
`swag/jsonname.NewNameProvider` and `sigs.k8s.io/yaml.YAMLToJSON` inlined. The
scanners match the module list, which is why they report it.

**Decision: fix** (the owner's call, 2026-12-14). A `go/bump@v2` step in each
definition's fetch phase, `github.com/go-openapi/swag/yamlutils@v0.27.1` with its
`# renovate:` marker, the lane of the 2026-11-09 entry. Upstream made the same
change: v0.27.1 on release-1.21 (cert-manager 9738, merged 2026-12-13) and on
master, and no release carries it, v1.21.3 being the latest stable one. Exit
condition: drop the step when an upstream release pins v0.27.1 or newer.

**Why not a `not_affected` statement, which the measurement would support.** A
statement names one published tag (Req 6.20), so it would be measured again for
every cert-manager release, and a scanner that does not read it goes on reporting
HIGH. The pin clears the finding for every reader at once. The measurement stays
here as the answer to whether the released images were exposed: they were not.

**What it unblocks.** This finding is the one uncovered thing the scan gate names
on both open Renovate pull requests that build cert-manager, #431 (x/net v0.65.0)
and #418 (the build layer), read from their check runs of 2026-12-14.

## 2026-12-14: a held finding says since when and why (task 24.2, #526)

**What was built.** On a day a repository is not looked at completely its
findings keep their last published clocks (Req 6.63, 6.64). Each such row now
carries `held_since`, the day those clocks were last computed, and
`held_reason`, and the status issue and the page draw both after the row's
status. A card counts its held findings and names the earliest day. The mark
`not re-attested today` of a row read from a report alone, in the data since
2026-12-06, is drawn in the same cell.

**The event of 2026-12-11 replayed.** The status published 2026-12-10T23:21:58Z,
grafana's fifteen rows with their attested texts, as the previous one; grafana
13.1.11 not re-attested, its reports carrying three of them; run through
main's tool (2d61c98) and the new one.

| Compared | Result |
| --- | --- |
| The new status with the one published that morning, 08:44:50Z | the fifteen rows equal in status, decision, dates, age, ceiling, digests and attested texts |
| The new status with main's tool on the same input | equal once the two keys are taken out; all fifteen rows marked, held since 2026-12-10, not re-attested today |
| The issue | fifteen table rows differ, each by the mark alone |
| The page | the same fifteen rows, grafana's card line (`; held 15, since 2026-12-10`) and one sentence of the introduction |
| A good day, the same input with 13.1.11 re-attested | no row marked, twelve turn fixed; the issue is byte for byte main's, the page differs by that sentence |

**What only the suites hold.** The other two reasons, a row held a second time
keeping its first day, a row held on a month's first run, and the rows that
carry no mark: computed again, fixed, removed, new on the failed digest. Not
seen in a run yet: that takes a day a digest is not re-attested or not
scanned, and no drill input reaches the transparency log or a scan.

## 2026-12-15: every image started once before it is published (task 17.5.2, #531)

**Why.** No step started an image before it was published: the e2e starts
one only through a chart, against the digest the chart pins. On 2026-12-14
valkey and valkey-compat 9.2.2 were built, scanned, signed and tagged by
build run 49225426072 (#432) without a start; the plain valkey image had never
been started by a test at any version, since the valkey chart runs the
`-compat` tag alone. In the thirty nights to 2026-12-14 the nightly published
ten new package sets with no pull request, the last cert-manager-cainjector's
in run 49400139991 (Req 5.11 to 5.14, added 2026-12-15, #529).

**What was built.** `scripts/smoke.sh` starts an image once, detached, with no
network, a read-only root filesystem and no capabilities, and passes when it
prints its definition's check text, `${VERSION}` replaced by the definition's
version, within 60 seconds. A pull request starts the image its build loaded,
by its image id, on linux/amd64; a release starts every declared platform of
the pushed index before the release-time scan. Each active definition
declares its check under `smoke:` in `catalogue-policy.yaml`, held by
`scripts/lint-smoke.sh`; a pull request that changes a check builds its
definition (`smoke_changed`); `scripts/lint-release-steps.sh` holds the two
steps and that line.

**The seven checks, run with the real script and docker on the published
tags.** 2026-12-15, linux/amd64, in this devcontainer:

| Definition | Printed (the notice's line) | Time |
| --- | --- | --- |
| cert-manager-cainjector, -controller, -webhook 1.21.3 | the line each logs as it starts, `"starting cert-manager ca-injector"` (`controller`, `webhook`), holding `version="v1.21.3"` | 1 to 2 s |
| grafana 13.1.11 | `grafana version 13.1.11` | 2 s |
| hardened-app 0.1.1 | `hardened-app 0.1.1 listening on :8080`, the container removed while it served | under 1 s |
| valkey, valkey-compat 9.2.2 | `Valkey server v=9.2.2 sha=00000000:0 malloc=jemalloc-5.3.0 bits=64 build=...` | under 1 s each |

No container was left behind.

**A fault, made up for the measurement.** The valkey 9.2.2 image with
`usr/lib/libssl.so.3` removed exited 127 after printing 37 lines: first
`Error loading shared library libssl.so.3: No such file or directory (needed
by /usr/local/bin/valkey-server)`, then 36 `Error relocating ... symbol not
found` lines. The script failed with
`::error title=smoke::valkey linux/amd64: did not print 'v=9.2.2 ' (Req 5.12)`.
Its first draft showed the last 20 lines under the error, and the run showed
that the line naming the cause was not among them; it now shows the first 10
and the last 10 with the count left out between, and the suite holds those 37
lines word for word.

**The pull request's own build.** Build run 49539770950 on #531 (head
9f7c37e) built seven legs: the pull request touches no `image/` file, and
`build.yml` alone builds the canary hardened-app, so the other six came from
`smoke_changed`, the base having no `smoke:` map (Req 5.14). Each leg's step
"start the image once, before it is scanned (Req 5.11, 5.12)" passed on the
image its build loaded, linux/amd64, and wrote its notice, for example
`hardened-app linux/amd64: started, printed '2026/12/15 12:30:25 hardened-app
0.1.1 listening on :8080' (Req 5.11)` and `valkey linux/amd64: started,
printed 'Valkey server v=9.2.2 ... build=9b7c630617a60fc9' (Req 5.11)`, read
through the check runs' annotations. The step on main, "start every platform
once", was skipped on every leg, as on every pull request.

**What only the suites hold.** A container still running at the limit, the
text on standard error, a refused `docker run`, lines the image prints that
would open a workflow command, the release's loop over platforms. Not seen in
a run yet: a start of every platform of a release, which the first release
after the merge gives, and a start that fails in CI, which the drill of task
17.5.3 gives.

## 2026-12-15: the start seen live, a failing start, a missing check and every platform of a release (task 17.5.3, #532)

**A failing start.** Drill #532, never merged, commit 8ba959b gave
hardened-app's check the text `hardened-app ${VERSION} listening on :9090`;
the image prints `:8080`. The changed check alone built hardened-app
(Req 5.14). Build run 49546415837 failed at "start the image once, before it
is scanned (Req 5.11, 5.12)", 13:06:48 to 13:07:48 UTC, the 60 seconds of the
limit, since hardened-app kept serving:
`hardened-app linux/amd64: did not print 'hardened-app 0.1.1 listening on
:9090' (Req 5.12)`. The local registry and the scan were skipped, and the
build gate was red (Req 5.12).

**A missing check.** Commit f4942a2 of the same drill removed hardened-app's
check. Validate run 49548727884 failed at "every active definition holds its
smoke check (Req 5.13)": `lint-smoke: hardened-app: definition
'hardened-app' has no smoke check; declare its check under smoke:, with the
text its start must print (Req 5.13)`. Build run 49548727621 refused the start
as well (`smoke_check`, exit 2). The drill was closed unmerged at 13:23 UTC.

**Every platform of a release.** The owner started build.yml by hand for
hardened-app at 13:31 UTC (run 49551704632, main a723e16; a dispatch always
publishes). The step "start every platform once, before it is scanned
(Req 5.11, 5.12)" ran 13:40:07 to 13:40:14 UTC and wrote two notices:
`hardened-app linux/amd64: started, printed '2026/12/15 13:40:10 hardened-app
0.1.1 listening on :8080' (Req 5.11)` and the same of linux/arm64 at
13:40:13, the image's arm64 code run under the emulation the job registers.
The release-time scan, the attestations, the signature and the tags followed:
hardened-app 0.1.1 is now the index
sha256:bb81960b4490a908ee1e2e51eefa17d18c2a9a4be11dc4d3b52b83446e815a67.

## 2026-12-15: every Go binary read for the functions an advisory names, stripped or not (task 23.5, #533)

*Images: every image a pull request builds. Track go-function-presence_20261210,
phase 4; the owner's option A of 2026-12-15 for the two databases.*

**What the pull request's scan says now.** For every Go binary of the image
and every advisory whose affected range holds one of its module versions, one
of four answers (`scripts/go-function-report.sh`, Req 6.13 to 6.16):
listed functions present, naming each; the package present with no listed
function; no listed package present; or not measured, with its reason. The
answer is read from govulncheck's extract, every function the binary holds,
inlined copies included, against the functions the advisory's entry lists. A
stripped binary is given its one symbol `go:func.*` back on a copy first
(`gofunc-address`, then objcopy), and govulncheck asks its own database and
`triage/go-advisories` as a database of its own (ADR 0007, amendment of
2026-12-15). A binary that cannot be read precisely is refused by name and
the evidence gate turns red on it (FR-3); findings never gate.

**Live, on #533 (head b3d577c, build run 49549494201).**

| Binary | Symbol table | Answers |
|---|---|---|
| cert-manager-webhook `usr/local/bin/cert-manager-webhook` (go1.27.4) | stripped, symbol given back | 7 listed functions present, 1 package present without a listed function |
| hardened-app `usr/local/bin/hardened-app` (go1.27.4) | stripped, symbol given back | 1 listed functions present, 4 package present without a listed function, 1 no listed package present |
| grafana server `usr/share/grafana/bin/grafana` (go1.26.11) | kept | 6 listed functions present, 3 no listed package present; x_DHC-2026-137181 listed functions present |
| grafana's zipkin and elasticsearch plugins (go1.27.3) | stripped, symbol given back | 7 listed functions present each |

- **The webhook's one "package present" row is GO-2026-6975** (otel). Before
  this step govulncheck reported it found on that stripped binary, every
  function the advisory names; the binary holds none of them.
- **openfga's entry, read from the folder:** the server holds the seventeen
  functions fix 9b420733 changes, as the triage of 2026-12-10 found by hand.
  Go's own entry GO-2026-7047 names no function and gives way to it.

**The drill, on #533 (head 2e2fe20, build run 49552799922).** That commit
took go1.27 out of `gofunc-address`'s table, as a new Go release would
arrive. The evidence gate was red on cert-manager-webhook and hardened-app
("built by "go1.27.4": a Go release whose module record this command does
not know") and on grafana's two plugins ("built by "go1.27.3": ..."), each
named; grafana's server, go1.26.11, was still read. The suite of the rescan
module was red too, its release table and the command's no longer agreeing.
Commit aa66fb1 restored the entry.

**What the review of the phase found, all taken test-first.** A read-only
reviewer ran crafted inputs through the scan and the report with the real
govulncheck. The two that mattered most:
- **An advisory spanning several modules** was answered from all its parts.
  GO-2024-2748 lists functions for k8s.io/apimachinery and none for
  k8s.io/kubernetes; a binary carrying the affected kubernetes code read "no
  listed package present". Each advisory is now answered from the parts
  whose module has a finding.
- **govulncheck's extract drops the package of functions inlined from a
  module whose path starts with `go.`**: its name parser takes `go.` for a
  compiler prefix (golang.org/x/vuln v1.6.0, `internal/buildinfo`). On the
  webhook, `go.uber.org/zap.AddCallerSkip` reads as `AddCallerSkip` with no
  package. Such a listed function, and a `go.` package listed whole, now read
  "not measured", never absent. Reporting this to Go's maintainers is the
  owner's call.

**Found while reading the results.** GO-2026-7051 (CVE-2026-97044, in
golang.org/x/net, severity unrated) affects the cert-manager images at x/net
v0.63.0; its fix is v0.64.0, and Renovate's #431 moves the pin to v0.65.0.

## 2026-12-15: correcting the readings of govulncheck on stripped binaries, and the six execute-path statements read with the step (task 23.6)

**What was wrong.** govulncheck in binary mode names a listed function as found
when it is compiled into the binary, as a copy of its own or inlined; it does
not say whether anything calls it. On a stripped binary it names every function
an advisory lists as found, never a module-only result. A module-only result on
a binary it reads precisely is a measured absence. Since #533 the build gives a
stripped binary its symbol back first and reports per advisory and binary
`listed functions present`, `package present, no listed function`, `no listed
package present` or `not measured` (ADR 0007; Req 6.13 to 6.16 as reworded
2026-12-10). Log entries are not edited; this one names the readings that took
govulncheck's answers for more than they measure.

**The readings, by section.** None of them led to a `not_affected` statement:
each ended in an acceptance, a transfer, a fix or a retraction, and the
reworded 6.14 forbids the same `not_affected` for a present function unless its
callers are read, so no decision taken on them changes.

| Section | What it read into govulncheck |
| --- | --- |
| 2026-07-26, UNDER INVESTIGATION, kin-openapi (#30) | "a symbol-level reachability question" |
| 2026-07-26, Post-bump rescan, what 13.1.1 changed | a reachability distinction govulncheck would settle |
| 2026-07-26, Evidence gap, stated plainly | that `-w -s` may degrade govulncheck to module level; it names every function instead |
| 2026-07-30, RETRACTED, CVE-2026-28377 (#27) | "a reachable symbol may not be excused" |
| 2026-07-30, Still open | "module-level results when it cannot resolve symbols" |
| 2026-08-04, TRANSFER, stdlib CVE-2026-27145, two plugins (#22) | `symbol` level as reachability, on two stripped plugins |
| 2026-08-05, FIXED, tempo (#23), and "This does not reopen the 2026-07-30 retraction" | "still linked and still called" |
| 2026-08-05, the other two stdlib findings (#24, #26) | both at `symbol` level on the same stripped plugins |
| 2026-08-07, TRANSFER, the zipkin plugin's own dependencies (#28, #39); 2026-08-13, TRANSFER, CVE-2026-46600 (#56) | "no symbol-level measurement backs these" |
| 2026-09-03, TRANSFER, the zipkin plugin again, nine findings | "govulncheck stops at module level" on a stripped plugin |
| 2026-09-03, TRANSFER, the server binary's own pins, thrift and grpc | a symbol- or package-level citation as the bar |
| 2026-10-12, CVE-2026-78669, x/net (#263) | "a reachable symbol forbids" |
| 2026-10-13, TRANSFER, the server binary, four findings; TRANSFER, the two plugins, stdlib HTTP/2 and ECH | presence read as all that can be said on a stripped plugin |
| 2026-10-13, Measured, and what govulncheck says about a stripped binary | the fact stated right, then mapped to the report's `not measured` row |
| 2026-10-18, ACCEPT, golang-jwt `ParseUnverified`; 2026-10-25, RE-DECIDED; 2026-10-29, the regression; 2026-11-05, the private report | "reachable": it is present, and `/whoami` calls it, so the acceptance stands under the caller clause |
| 2026-10-21, not affected, CVE-2026-100351 (#274), CVE-2026-100353 (#276), CVE-2026-100349 (#287); 2026-10-23, CVE-2026-100352 (#275) | a reading of the server's function table, or of its disassembly, filed under 6.15's structural basis; under 6.15 as reworded it is an absence basis, and for #275 a call-site basis |
| 2026-12-02, the six execute-path statements name their evidence kind (F22) | the kind `govulncheck` as "finds no reachable vulnerable symbol"; since this day it means every listed function absent, and `callers` is a fourth kind |

**The six statements, read with the step.** The step's two scripts at main
94f63b7, run here with govulncheck v1.6.0 and Go's database at
golang/vulndb e5e51932 (2026-12-11), on the published grafana builds. Today's
13.1.11 (index b6974949, amd64 b2ce3f12) carries none of the six advisories'
module versions, so its report has no row for any of them; the counts of its
binaries equal those of build run 49549494201. The builds the entries measured
were read instead: 13.1.7 (amd64 e4f626e9), 13.1.5 (amd64 8c047d86) and 13.0.4
(amd64 46607ae2).

| Statement | Kind | Build | The step's answer | Agrees with its entry |
| --- | --- | --- | --- | --- |
| CVE-2026-100351, GO-2026-6769 | function-table | 13.1.7 | no listed package present | yes: `ValidationHandler.ServeHTTP` and `.validateRequest` absent, as read |
| CVE-2026-100353, GO-2026-6800 | function-table | 13.1.7 | no listed package present | yes: all nine named functions absent |
| CVE-2026-100349, GO-2026-6804 | function-table | 13.1.7 | no listed package present | yes: `ValidateResponse`, `decodeValue` absent |
| CVE-2026-100352, GO-2026-6795 | function-table | 13.1.7 | listed functions present, 24 | yes on presence; the caller clause's first case: `Schema.VisitJSON` runs on every alerting-rule write, and the 2020-12 validator inside it is chosen only by an option set in a function nothing calls |
| CVE-2026-42151, GO-2026-5710 | structural | 13.0.4 | not measured: Go's entry names no function | nothing to compare (Req 6.16); the structural basis stands alone |
| CVE-2026-84445, GO-2026-6443 | function-table | 13.1.5 | listed functions present: `internal/transport.http2Server.HandleStreams` and `.operateHeaders`, in the server and both plugins | **no**: the entry read the xDS packages and `grpc.NewServer`, not these two transport functions or their callers |

**Each listed function, as the step answered** (13.1.7's server for the
four kin-openapi statements, 13.1.5's three binaries for CVE-2026-84445):

- CVE-2026-100351, two listed, both absent: `openapi3filter.ValidationHandler.ServeHTTP`, `.validateRequest`.
- CVE-2026-100353, fourteen listed, all absent: `openapi3filter.MultipartBodyDecoder`, `UrlencodedBodyDecoder`, `ValidateParameter`, `ValidateRequest`, `ValidateRequestBody`, `ValidateResponse`, `ValidationHandler.ServeHTTP`, `buildResObj`, `cookieParamDecoder.DecodeObject`, `headerParamDecoder.DecodeObject`, `pathParamDecoder.DecodeObject`, `urlValuesDecoder.DecodeArray`, `.DecodeObject`, `.parseArray`. The entry named nine of them; the other five lie in the package it read as holding no function.
- CVE-2026-100349, eight listed, all absent: the first seven of the list above, and `decodeValue`.
- CVE-2026-100352, twenty-four listed, all present: `openapi3.Schema.VisitJSON`, `T.ValidateSchemaJSON`, and the `Validate` method of `Callback`, `CallbackRef`, `Components`, `Content`, `Encoding`, `Header`, `HeaderRef`, `MediaType`, `Operation`, `Parameter`, `ParameterRef`, `Parameters`, `PathItem`, `Paths`, `RequestBody`, `RequestBodyRef`, `Response`, `ResponseRef`, `Responses`, `Schema`, `SchemaRef`, `T`. The entry read the callers of `VisitJSON`, `T.Validate`, `MediaType.Validate` and `Parameter.Validate`, and for the rest the two calls from outside the module and the spec-time validation nothing calls.
- CVE-2026-42151: Go's entry lists none.
- CVE-2026-84445, three listed: `internal/transport.http2Server.HandleStreams` and `.operateHeaders` present, `internal/xds/server.RouteAndProcess` absent, in the server and in both plugins alike.

The same run on 13.1.11 answers the hand-written openfga entry
(`x_DHC-2026-137181`, triage/go-advisories) in the server as `listed functions
present`, naming all seventeen of its functions, the answer the hand
measurement of 2026-12-10 gave; build run 49549494201's notice gives the answer
without the count.

**CVE-2026-84445.** Its statement names the version-independent product
`pkg:oci/grafana`. Under 6.14 as reworded, two listed functions present forbid
`not_affected` by execute path unless every call into them is read in code the
entrypoint never runs; these are the gRPC server's request path, which the entry
says the server and both plugins serve. No published build of the supported set
carries grpc in the advisory's range today (13.1.11: v1.83.2 in the server,
v1.85.0 in the plugins), so the statement suppresses nothing now; it would on a
build that brings grpc back into the range. Put to the owner on 2026-12-15 in
the pull request of task 23.6: what is appended for it.

**Raw outputs.** The step's reports, the per-function lists, the digests and
the harness are kept outside the repository, under
`/workspace/tmp/dhc-f67-phase5-20261215/` (runs/, six-rows.txt,
per-function.tsv).

## 2026-12-15: require-image-digest in the kind Kyverno 1.20 runs (task 22.3, #540)

**What changed.** `policies/require-image-digest.yaml` is a `ValidatingPolicy`
of `policies.kyverno.io/v1`: one CEL expression over the containers, the init
containers and the ephemeral containers, each image held to
`^[^@]+@sha256:[a-f0-9]{64}$`, reaching a Deployment's pod template by default
(task 1.2 of the track). The first of the four published policies; the other
three stay of the old kind for now, and the pin stays 1.19.2, which runs both.

**How it is held.** Under the 1.19 pin a self-test row passes against either
kind, because a new-kind policy has no rule names (task 1.3, re-run this day:
the policy's rows marked `isValidatingPolicy: true` passed 15 of 15 against the
old policy). Kyverno 1.20.0 refuses the old kind at load, so validate now also
runs `policies/tests/next/` under it (`install-tool.sh kyverno-next`, 1.20.0
beside the pin until phase 6): the policy's verdict on all eleven resources.
The first run in CI: validate run 49660315738, the step "kyverno policy tests
under Kyverno 1.20, the moved policies (Req 4.6)" green, and the pinned
self-test and the chart gate green beside it.

**The live exercise.** Commit 09484f6 made the hardened-app chart render its
image by tag alone, `ghcr.io/mm-weber/dhc/hardened-app:0.1.1-alpine3.23`.
Chart gate run 49663025511 failed at the step "render every chart and gate
with kyverno (Req 4.6)" (check run 152966511320); validate (49663025503) and
the hardened-app e2e stayed green. The job log, which names the policy, is not
readable from where this was written; the commit changed nothing but the image
reference, which neither `restrict-registries` (the registry is the declared
namespace) nor `require-nonroot` reads, and the same `kyverno apply` call on
the same rendering here names `require-image-digest`, fail 1. Commit 7f133d0
restored the chart.

## 2026-12-15: CVE-2026-84445's not_affected statement corrected, the owner's option A (task 23.6)

**What was decided.** The correcting entry of task 23.6 read the statement on
CVE-2026-84445 with the Go step: two functions Go's entry lists,
`internal/transport.http2Server.HandleStreams` and `.operateHeaders`, are
compiled into grafana 13.1.5's server and both plugins, the gRPC server's
request path, and the entry of 2026-09-18 read neither them nor their callers.
Under Req 6.14 as reworded on 2026-12-10 that forbids `not_affected` by execute
path. The owner chose option A on 2026-12-15: the claim is corrected, not read
again. The other choices were to read the callers on a build no longer shipped
(B) or to keep the claim with ledger row 6.14 `defect` (C).

**What is appended.** `triage/vex/CVE-2026-84445.openvex.json` gains a second
statement on the same product, `pkg:oci/grafana` with the subcomponent
`pkg:golang/google.golang.org/grpc`, status `under_investigation`, timestamp
2026-12-15T21:24:00Z. VEX here is additive (Req 6.22; finding F23, the owner's decision of
2026-12-01): the claim of 2026-09-18 stays, and the newest statement decides
(`scripts/compile-vex.sh`). This is the first correction of a published claim
under that rule.

**What it changes.** Nothing today: no supported grafana build carries gRPC in
the advisory's range (13.1.11: v1.83.2 in the server, v1.85.0 in the plugins).
On a build that brought an affected gRPC back, the finding would no longer be
suppressed by this statement: it would stand in the scan gate and ask for a
decision. Ledger row 6.14 is `exercised` again.

## 2026-12-15: Trivy starts with none of its own suppression inputs and no setting of its own, one id with one statement refused, the cited section names its CVE, the fix box names its issue (batch 3 pull request A, #536)

*Images: grafana and hardened-app (the drills' builds). Conductor track requirements-check_20261122,
plan 2.4, batch 3, pull request A: the owner's decisions of 2026-12-10 on F64,
F65, F66 and F68, and the owner's decision B of 2026-12-15 on the review.*

**What the scan applies now (F65, Req 6.70).** `scripts/scan-image.sh` (the
gate, the release, the rescan) starts Trivy with `--config ''`,
`--ignore-policy ''` and `--ignorefile` naming the definition's exceptions
file, or `''` when it has none. `scripts/vex-consumer.sh` (the portability
check) passes the same three, its ignore file empty.

**Measured before building, on Trivy 0.77.0 offline** (the probe and its
output, unedited, with checksums:
conductor/tracks/requirements-check_20261122/readings/batch3-pr-a-2026-12-15/).
A `trivy.yaml` in the working directory (`ignorefile:` or `ignore-policy:`),
`TRIVY_CONFIG`, a `.trivyignore` and `TRIVY_IGNOREFILE` each hid
CVE-2022-28346 without the flags and none did with them. `TRIVY_IGNORE_POLICY`
still hid it with `--config ''` and `--ignorefile ''` given, until
`--ignore-policy ''` was added, so both scripts pass three flags, not two.

**Live, on #536.**
- **The drill** (commit 692eeb9): the openfga exception of grafana copied for
  the zipkin plugin's path with its statement unchanged. Validate run
  49586961471 was red at its step "accepted-risk lint for the risk treatment
  lane (Req 6.11, 6.12)" with `risk treatment (Req 6.25): entry 1 repeats the
  id 'CVE-2026-137181' and the statement of entry 0`. Commit c5f6011 removed
  the copy.
- **The scan** (build run 49586961565, the same commit): the changed
  exceptions file made the pull request build grafana, whose scan step ran
  `scan-image.sh` with the three flags on the runner's Trivy 0.77.0. The scan
  gate passed: the openfga finding stayed suppressed by its exception through
  the explicit `--ignorefile`. The first run of Req 6.70.

**The fix box (F64, Req 6.5).** A cve issue the rescan files from now on asks,
in its third box, for a version-bump or rebuild pull request that names the
issue's number in its description or in a comment, with no closing keyword.
An issue filed before keeps its wording: the rescan rewrites only an issue's
EPSS and KEV rows.

**The review round.** A read-only reviewer ran the two scripts against Trivy
0.77.0 offline, old code against new, and found no regression: an exceptions
file still suppresses, and the closed routes stay closed with `--remote
--platform` and `--vex` given. Nine findings, eight taken here: three tests
that a wrong implementation could pass were pinned (the path rule of 6.25 on
its own, the consumer's flags on the `--vex-oci` path, the fix box's exact
line); the new error now points at the copy's own line, and two entries
without a statement are not called one statement written twice; four
document sentences that said more than was measured were narrowed. The
ninth went to the owner: environment variables for options the scripts do
not pass still changed a scan. With all three flags given,
`TRIVY_SKIP_DIRS`, `TRIVY_SKIP_FILES`, `TRIVY_IGNORE_STATUS` and
`TRIVY_SCANNERS` each took the reviewer's report from 22 findings to 0, and
`TRIVY_VEX` applied a document of its own to an image with no compiled
one; a variable in a step's `env:` block passes every lint.

**The owner's decision B of 2026-12-15.** Of four options (leave it; refuse
where Trivy starts; override the measured options one by one; lint the job
and step blocks), the owner chose the refusal: both scripts refuse to start
Trivy while a `TRIVY_*` variable other than `TRIVY_DB_REPOSITORY`, the
database's address, is set, and fail naming it. Req 6.70 is reworded
in #539, which merges before this pull request. On #536: the drill commit d9e7c05 set
`TRIVY_SKIP_DIRS: usr/local/bin` in the env of build.yml's step "Trivy scan
(VEX + accepted risk)"; validate stayed green, and build run 49656576035 was
red at that step on hardened-app with `scan-image: the environment sets
TRIVY_SKIP_DIRS, Trivy settings other than TRIVY_DB_REPOSITORY, which can hide
findings, so localhost:5000/mm-weber/dhc/hardened-app:scan was not scanned (Req
6.70)`. The control commit 0f315d5 removed the setting and kept a comment, so
the canary built once more: build run 49658482179 scanned hardened-app with
`TRIVY_DB_REPOSITORY` set, as build.yml and rescan.yml set it, and passed. Commit
b191598 put build.yml back as on main.

**The cited section names its CVE (F66).** A statement with
`vulnerable_code_not_in_execute_path` must cite at least one section that
names its CVE id, or an advisory id (`CVE-`, `GHSA-`, `GO-`) its
`vulnerability` lists under `aliases`; a citation of the log's title, whose
section is the whole file, names nothing. The check reads that the section
names the CVE, not that it is about it: a section that mentions the CVE in
passing satisfies it (the second review found 10 of the 30 cross-copies of
the six real citations pass), and that the evidence fits stays with the
reviewer. The six statements of today pass: each cited section names its own
CVE.

**Second review.** A read-only reviewer read F66 and decision B as built.
Taken test-first: a citation of the log's title no longer counts as a
section; only a list of advisory-id aliases counts; a malformed statement is
named instead of a traceback; the database's address must be the one the
policy file declares (`feeds.trivy-db`), so a step that writes another one to
`$GITHUB_ENV` is refused; and tests that a wrong implementation could pass
were pinned. Put to the owner: Trivy also starts outside the two scripts, to
convert the scan report for its attestation (build.yml and
`scripts/reattest.sh`), where a root `trivy.yaml` with `severity: [CRITICAL]`
cut the attested report from 22 findings to 6; and environment routes not
named `TRIVY_` (`XDG_CACHE_HOME` pointing at an empty database gave 0
findings; `BASH_ENV` runs code before the script).

**Found by the pull request's own checks.** Validate run 49589238806 failed
at "consumer-smoke unit tests (Req 9.13)": that suite read the order of
trivy's arguments, which the consumer's three new flags changed. The
orchestrator had run only the suites of the changed files; the check now
asks that the `--vex oci` reading was taken, wherever it stands.

## 2026-12-16: restrict-registries in the kind Kyverno 1.20 runs, over three container lists (task 22.4, #541)

**What changed.** `scripts/render-verification.sh` writes
`policies/restrict-registries.yaml` as a `ValidatingPolicy` of
`policies.kyverno.io/v1`: each image of the containers, the init containers
and the ephemeral containers must start with `verification.registry` and a
slash, a prefix test where the old pattern held a glob. The second of the four
published policies; the pin stays 1.19.2, which runs both kinds.

**One verdict changes, on purpose.** The old pattern read containers and init
containers only, so a pod whose ephemeral container (the kind `kubectl debug`
adds) came from another registry passed. The spec's open question 3 drafted
the third list, and with no answer the draft stands. The new fixture
`foreign-ephemeral-pod` was seen failing its row ("Want fail, got pass") under
1.20.0 and 1.19.2 before the renderer read that list. The four charts pass
either way: cert-manager 9, grafana 3, hardened-app 3, valkey 3, fail 0, under
1.19.2, as on main.

**How it is held.** The policy's verdict on all thirteen resources is in
`policies/tests/next/`, run under Kyverno 1.20 in validate (26 rows with the
digest rule's), and those rows were seen refused at load against the old-kind
rendering before the new rendering was committed. A second new fixture,
`foreign-registry-deployment`, is the Deployment that fails this rule (FR-4):
it passed at once, and a scratch policy that passes every controller turned
its row to "Want fail, got pass" while the two passing Deployments stayed
green. The renderer's suite reads the rendered file's kind, name, prefix and
lists from the parsed YAML (165 checks), and its hand-edit case now edits the
namespace prefix, which the old and the new text share. First CI run: validate
run 49683654964, the drift check, the renderer's suite and both self-tests
green.

**The live exercises.** Commit 2ab4aa9 widened the committed rendering by
hand to `startsWith('ghcr.io/')`: validate run 49686343070 red at the step
"verification renderings drift check (Req 7.8, 7.9)", its annotation on
`policies/restrict-registries.yaml`: "render-verification:
policies/restrict-registries.yaml differs from its rendered form (Req 7.9);
edit catalogue-policy.yaml and re-run scripts/render-verification.sh". The
chart gate stayed green, since the wider prefix admits every chart. Commit
ad88e48 restored the file. Commit f2b175a named the hardened-app chart's
image `docker.io/mm-weber/hardened-app`, its digest unchanged: chart gate run
49694829895 red at the step "render every chart and gate with kyverno (Req
4.6)", and validate run 49694829914 red at "renovate config + manager
fixtures", as drill #323 saw on 2026-10-26; the drift check green at the same
head. The job log that names the policy is not readable from where this was
written; the same `kyverno apply` call here, on that commit's rendering of the
chart under 1.19.2, printed "policy restrict-registries -> resource
default/Deployment/hardened-app failed", pass 2, fail 1. The next commit
restored the chart.

## 2026-12-16: the conversion of a scan report starts Trivy as the scan does (batch 3 pull request A, #536)

*No image changes. Conductor track requirements-check_20261122, plan 2.4,
slices 63 to 66; the owner's answer of 2026-12-16 (option A) on the second
review of #536; Req 6.70 widened in #539, merged that day.*

**What was open.** Trivy also starts to convert a scan report into the
image's signed `cosign-vuln` attestation, at release (build.yml) and in the
daily re-attestation (`scripts/reattest.sh`), and that run read every setting
the scan no longer reads.

**Measured on Trivy 0.77.0 offline** (the probes and their output under the
track's readings, batch3-pr-a-convert-2026-12-16), on a report of 22
findings: a `trivy.yaml` with `severity: [CRITICAL]`, or `TRIVY_SEVERITY`,
cut the signed record to 6; a `trivy.yaml` with `ignorefile:` or
`ignore-policy:`, a `.trivyignore`, `TRIVY_IGNOREFILE` or
`TRIVY_IGNORE_POLICY` each removed a finding; all of them at once left 5.
With `--config ''`, `--ignorefile ''`, `--ignore-policy ''` and
`--severity` given, every input and all at once kept 22. The scan stays
right meanwhile, so nothing turns red: CVE-2026-85280 (#520, HIGH, the three
cert-manager images from 2026-12-12 to 2026-12-15) would still have been
filed while their re-signed records left it out.

**What is built.** Both conversions go through
`scripts/convert-vuln-report.sh`, which reads the policy of the root it is
given and checks Trivy's environment through `scripts/trivy-env-check.sh`,
the one check the scan, the consumer check and the conversion now share.
A third read-only review compared the script's output with a plain
conversion on 58 real reports (57 of a dry run, one of grafana): identical
but for the two timestamps. Its first live run is the first release and the
first re-attestation after the merge.

**Still open, put to the owner.** The rescan's consumer check runs the
published verification recipe, `trivy image --vex openvex.json ...`, on each
image as a consumer would, in the checkout and its environment, without the
flags or the check: a start of Trivy that the widened 6.70 covers.

## 2026-12-16: the restricted standard as Kyverno's nineteen published policies, carried unedited (task 22.5, #543)

**What changed.** `policies/require-nonroot.yaml`, Kyverno's built-in
`validate.podSecurity` at level restricted, version v1.32, is gone: Kyverno
1.20 runs no built-in check of the standard. In its place the chart gate and
the self-test apply `policies/pod-security-vpol/`, Kyverno's nineteen
published `ValidatingPolicy` files of the standard, copied byte for byte from
`kyverno/policies` at commit 16957b00faccdec146dc85a6c62a6b27799ba912 (fetched
fresh on 2026-12-16 and equal to phase 1's measured copy), with a record of
their source and a `SHA256SUMS`. `scripts/lint-carried.sh` holds each file to
its line in validate (Req 7.14); moving to a newer commit is register row M35.

**The same verdicts.** On the thirteen fixtures of `policies/tests/` the
carried set gives under 1.19.2 and 1.20.0 the verdict `require-nonroot` gave
on main under 1.19.2, every one; on the four charts the gate's call passes
cert-manager 63, grafana 21, hardened-app 21 and valkey 21, fail 0, under
both. The one difference phase 1 measured, a pod in its own user namespace
(`hostUsers: false`) that leaves `runAsNonRoot` unset and runs as UID 0, now
passes; no chart and no fixture sets `hostUsers` (ADR 0006, point (a), the
owner's answer A of 2026-12-15). The self-test now holds one failing fixture
per carried policy, fifteen failing their policy alone and four with their
restricted twin, and `escalation-deployment`, the Deployment that fails the
standard (FR-4): 693 checks under each version, each new fail row proved by a
run with its policy's file left out.

**A detour, found by CI and fixed on the branch.** The check's first version
read file names out of `sha256sum --check`'s report. The runner's sha256sum,
a newer GNU coreutils than the devcontainer's 9.1, quotes a name holding a
space there, so validate run 49712533315 named one file twice; the check now
reads sha256sum's exit status one line at a time, and the suite's case 15
holds it under a stand-in that quotes the same way (run 49713625388 then
showed a fault of that case's own read-back, fixed in 17e5367).

**The live exercises.** Commit 72ab910 changed one byte of the carried
`disallow-host-path.yaml` (its title, "hostPath" to "hostpath"): validate run
49716736574 red at the step "carried policies match their recorded checksums
(Req 7.14)", its annotation on `policies/pod-security-vpol/disallow-host-path.yaml`:
"lint-carried: policies/pod-security-vpol/disallow-host-path.yaml: differs from
its recorded checksum in policies/pod-security-vpol/SHA256SUMS; a carried file
is upstream's text, unedited: restore it from upstream at the commit its folder
records (Req 7.14)". The chart gate stayed green, a title changing no verdict.
Commit 85c6d50 restored the file. Commit 199455a set the hardened-app chart's
`allowPrivilegeEscalation` to true: chart gate run 49717105823 red at the step
"render every chart and gate with kyverno (Req 4.6)", validate run 49717105796
green with its checksum step, which shows the restore. The job log that names
the policy is not readable from where this was written; the same call here, on
that commit's rendering under 1.19.2, printed "policy
disallow-privilege-escalation -> resource default/Deployment/hardened-app
failed", pass 20, fail 1. Commit c3df29f restored the chart.

## 2026-12-16: the consumer smoke checks Trivy's environment, the workflow lint refuses settings that steer a tool (batch 3 pull request B, #545)

*No image changes. Conductor track requirements-check_20261122, plan 2.4,
slices 67 to 69; the owner's answers of 2026-12-16 on the two points #536
left open; Req 7.10 widened in #544.*

**What is built.** `scripts/consumer-smoke.sh` runs `scripts/trivy-env-check.sh`
on the root before the published recipe and refuses to run it while a
`TRIVY_` setting other than the declared database address is in the step's
environment (Req 6.70); the recipe already ran in an empty folder, so no file
of the repository reached it, and its commands stay as published.
`scripts/lint-workflow-policy.sh` refuses a `TRIVY_` or `XDG_` name, `HOME`,
`BASH_ENV` or an exported shell function set in a job's or a step's `env:`
block, assigned in a step's run text, written to `$GITHUB_ENV` as `NAME=value`
or `NAME<<EOF`, or exported with `export -f` or `declare -fx`, unless the
policy file declares it (Req 7.10). No workflow sets such a name today below
the top level.

**The review and the owner's option A.** A read-only review of #545
(its report and results kept raw under the track's readings,
batch3-pr-b-review-2026-12-16) found the lint caught the plain forms and missed other spellings
bash and GitHub honour: a job container's `env:` or `options`, a `shell:`
line, `typeset -fx` and other function exports, `set -a`, a `printf` into
`$GITHUB_ENV`; and it raised false alarms on comment lines and printed text.
The owner chose option A of three (close the cheap gaps and write the rest
into the manual as known limits; a guard where Trivy runs; keep it as built):
each gap closed test-first (RED/GREEN-215 to 224), the false alarms removed,
the set-again rule for a declared name reading the same places, and the
limits listed in the manual's scan gate, step 5 (a name built by `eval`, a
`read`, `printf -v`, a JavaScript step, `$GITHUB_PATH`). The smoke now
writes its reports when it refuses, and the rescan's summary says it was not
run and why instead of counting zeros (rule R10).

**Live, on #545.** The drill commit 8467fbc0 set `XDG_CACHE_HOME:
/tmp/empty-cache` on build.yml's step "Trivy scan (VEX + accepted risk)".
Validate run 49774957841 was red at its step "workflow schedule + permissions
vs policy file (Req 7.10)" with `lint-workflow-policy: build.yml: job
'release' step 'Trivy scan (VEX + accepted risk)' sets 'XDG_CACHE_HOME' in its
env block, a variable that steers a tool from outside the scripts, and
workflows.build.yml.env does not declare it (Req 7.10)`. Commit 38b79d6e put
build.yml back as on main. The smoke's check first runs live at the next
daily rescan, with the declared address set.

**Found on the way.** The same drill commit built the hardened-app canary
(build run 49774957777), and its scan gate was red, not because of the drill:
five HIGH findings in Go's standard library at v1.27.4, CVE-2026-97044,
CVE-2026-97047, CVE-2026-97048, CVE-2026-97049 and CVE-2026-97053, each fixed
in Go 1.26.12 and 1.27.5, were in Trivy's database by then. This morning's
builds of #536 did not report them. Every image whose binaries were built with
Go 1.27.4 carries them; Renovate's #502 moves the toolchain to 1.27.5.

## 2026-12-17: verify-catalogue-images in the image kind Kyverno 1.20 runs, applied before the merge to every published digest (task 22.6, #551)

**What changed.** `scripts/render-verification.sh` writes
`policies/verify-catalogue-images.yaml` as an `ImageValidatingPolicy` of
`policies.kyverno.io/v1`: one keyless attestor per declared role, named for
the role without its hyphen, each naming `verification.rekor` as its log
address (`cosign.ctlog.url` alone, Req 7.13); the releaser's signature
demanded of every image in containers, init containers and ephemeral
containers; one attestation demand per declared type from its roles (the SPDX
SBOM from the releaser, the OpenVEX from the releaser or the re-attester, both
attestors in one call); under `release.provenance: required` one more
demand, the SLSA provenance from the releaser with the five declared values
compared on its predicate. Parsed, the shipped rendering equals the policy
phase 1 applied in run 49596694605, and the `required` rendering equals its
counterpart there. The daily proof's script needed no change: phase 1 ran it
over the image kind's recorded reports, and its suite now replays them.

**How it was built.** Test first, one property at a time: the first slice
switched the kind and wrote the signature demand alone, the old kind's checks
of the other properties leaving the suite; each later slice brought one back
in the image kind, seen failing before the renderer wrote it (the SBOM, the
OpenVEX, every declared type and an empty map, the log address, the whole
text, the provenance, the drift between modes). The renderer's suite holds
191 checks.

**The run before the merge (FR-12).** Spike run 49936356402 on pull request
#401, which never merges, applied the bytes of this branch's renderings:
under Kyverno 1.19.2 (check run 153913242224) and 1.20.0 (check run
153913241923) the shipped rendering admitted all 35 tag-referenced digests of
the day's enumeration and refused the declared control,
`ghcr.io/mm-weber/dhc/grafana@sha256:46607ae2...`, with "the image carries no
signature from the releaser (Req 2.23)"; the `required` rendering admitted
the pair's digest with provenance (`hardened-app@sha256:de937d87...`) and
refused the one without (`c559928e...`) with "no SLSA provenance attestation
from the releaser with the five declared values (Req 2.28)", under both
(check runs 153913242036 and 153913241942). Today's old-kind policy, applied
beside them, admitted the same 35 and refused the control. A detour: the
spike's first push did not start the run, because #401 had a merge conflict
with main and GitHub runs no pull-request workflow then; main was merged into
the spike branch (two usage lines of `install-tool.sh`), and the run started.

## 2026-12-17: the Kyverno pin at 1.20.0, the last of the old kind gone (task 22.7)

**What changed.** `scripts/install-tool.sh` pins Kyverno 1.20.0; its sha256
`06b8f3ca7b5626473be8fb4d343ad54ab84e317142766f72420e7d44b80942e2` was read
from two sources, the release's `checksums.txt` and GitHub's digest of the
release asset, and equals what phase 2 recorded for `kyverno-next`. That second
pin is gone, with validate's second Kyverno step: the pinned self-test,
`kyverno test policies/tests/`, runs the one manifest, back at
`policies/tests/kyverno-test.yaml` as `dhc-policy-gate`, under 1.20.0 (693 of
693 here, and under 1.19.2 too). Renovate's #411 offered the version line
alone; the move was made on this track's branch instead (register row M1:
the checksum is a human's).

**What is left of the old kind (FR-14).** A search of the tracked files for
`ClusterPolicy`, `verifyImages`, `podSecurity`, `autogen-` and `v1.32` finds
dated records (the requirements' amendment notes, the design's history, the
ADRs' dated notes, register row M5's 2026-12-05 measurement, closed items),
raw readings (`data/`, the track's readings), the statement FR-14 asks for (the
manual's "Which Kyverno serves these policies" and the lane's row), comments
that give the reason for the kind (`policies/require-image-digest.yaml`,
`scripts/render-verification.sh`, the self-test's "without an autogen- rule"),
and Helm's own `podSecurityContext` key in two charts' values; nothing that
runs the old kind. The open item of `tasks/todo.md` on the deprecated kind is
closed.

**Phase 5's first rescan on main.** The owner dispatched rescan run
50033099609 on main b7f3609 (#551's policy and one update round after it):
its step "invariants (Req 2.21, 2.24, 6.44, 6.51)", which runs
`scripts/verify-catalogue.sh` against every tag-referenced digest and the
declared control and fails on a digest not admitted or a control admitted,
was green under the 1.19.2 pin. Scheduled rescans start many hours after
their 06:17 cron (the last six between 17:22 and 02:26 UTC), so none had run
between #551's merge at 01:25 UTC and the dispatch at 10:36 UTC.

## 2026-12-17: the first runs on main under Kyverno 1.20, the Kyverno track complete

On aa78c24, #553's merge: validate run 50057713385 green (the pinned
self-test under 1.20.0, 693 checks, and the carried policies' checksum
check); chart run 50057713168 green (the four charts at the gate under
1.20.0); the owner's dispatched rescan 50087212880 green at its step
"invariants (Req 2.21, 2.24, 6.44, 6.51)", where `scripts/verify-catalogue.sh`
applies the image policy under the 1.20.0 pin to every tag-referenced digest
and the declared control. #411, Renovate's bump, is closed with a comment
pointing to #553. Track kyverno-policy-kinds_20261209 is complete: seven pull
requests, #506, #537, #540, #541, #543, #551 and #553.

## 2026-12-17: the consumer recipe follows the declared attestations (task 25.1)

**Before.** The recipe that `scripts/render-verification.sh` writes into
README.md and the manual always held the SPDX SBOM step from the releaser and
the OpenVEX step (from the releaser when no OpenVEX was declared), and never a
step for `cyclonedx` or `vuln`, whatever `verification.required.attestations`
declared, while the verification policy has followed the declaration since
task 22.6 (measured 2026-12-16 in its slice 5.1c2).

**Now.** One step per declared type, in the order SBOM, CycloneDX,
vulnerability report, OpenVEX, so the OpenVEX step stays above the scan steps
that read its file; none for a type not declared, and the scan steps read
`openvex.json` only when the OpenVEX is declared. A type of one role gets the
one-role step; of several, a chain in braces, any one sufficing. Each role a
step names gets its own variable (the signing role `BUILD`, `re-attester`
`RESCAN`, any other its name upper-cased with `-` as `_`), written once in the
order of `verification.roles`; the render is refused by name when two named
roles share a variable, when a role would take `REF` or `ISSUER`, or when its
variable is no shell name. This repository's two blocks are byte for byte
what they were, held by the suite's case 10a and by `--check`; the suite's
cases 14 to 21 hold the rest, two of them running a rendered step under
`set -euo pipefail` with a stand-in cosign.

## 2026-12-18: a provenance value holding a line separator is refused by name (task 25.2)

**Measured first** (2026-12-17, `data/provenance-value-escapes-2026-12-17.md`):
a provenance expectation holding U+0085, U+2028 or U+2029, written raw by the
renderer as before, made PyYAML and yamllint stop at a syntax error in the
rendered policy, made Kyverno 1.20.0 drop the whole policy without a word (0
rules applied, exit 0), and split the recipe's provenance step in two for the
consumer smoke test's parser; jq and CEL read the character right when they
got it, and written as an escape every reader got the declared value.

**Decided** by the owner on 2026-12-18: refuse by name (open question 1, A).

**Built** test first: under `release.provenance` required or report, the
renderer refuses such a value with one line naming the key and the character
by its code point, and writes nothing; under off it reads no expectation, as
before. The suite's case 9e holds each character under each mode and the
refusal in a second key. This repository's renderings are unchanged.

## 2026-12-18: the first runs on main after tasks 25.1 and 25.2, both tracks complete

On 91fb6e4, #558's merge: validate run 50201989197, build run 50201989364
and chart run 50201989368 green. On 08af26a, #559's merge, which holds
91fb6e4: validate run 50204565146, build run 50204565250 and chart run
50204565203 green; the owner's dispatched rescan 50204875281 green at its
step "consumer smoke test (Req 9.13)", which runs the recipe from README.md
against a supported full-release digest, and at "invariants (Req 2.21,
2.24, 6.44, 6.51)". Tracks recipe-declared-types_20261217 (#556, #558) and
provenance-value-escapes_20261217 (#556, #559) are complete, and with them
task group 25.

## 2026-12-18: the valkey compat variant re-decided for 92 days

*Images: valkey-compat (no rebuild: only `chart/valkey/` changes). Register row
M13, Req 4.8.*

**The decision.** The chart keeps deploying `valkey-compat`, the runtime image
plus busybox, because the upstream chart's init container still needs a shell.
Measured on chart 1.1.1 (2026-12-09), the newest release, with `helm pull` and
`helm template` on its default values: `templates/_pod.tpl` renders the init
container `init` unconditionally, from the main container's image
(`docker.io/valkey/valkey:9.2.2` for both in that render), running
`/scripts/init.sh`, which starts `#!/bin/sh`. The pinned chart, 0.12.1, reads the
same through `triage/upstream/checks/valkey-helm-init-container.sh 0.12.1`.
`decided_at` moves to 2026-12-18, `review_by` from 2026-12-24 to 2027-03-20.

**Why 92 days.** The exit is still upstream: valkey-io/valkey-helm#263, the init
container from an image of its own, which the maintainer agreed to on #247
(2026-09-22). It was rebased onto chart 1.0 and marked ready for review on
2026-11-23; the maintainer has not answered since, and 1.1.0 (2026-12-01) and
1.1.1 shipped without it. With no release in sight that carries it, the owner
renewed for the longest period `compat_ceiling` allows (option 1 of the
session's put of 2026-12-18; the others were one month, letting the date lapse,
which turns validate red on every pull request from 2026-12-25, and a fork of
the chart, declined on 2026-08-25 under Req 4.1).

**Found on the way.** `checks/valkey-helm-init-container.sh` reads the init
container in `templates/deploy_valkey.yaml`, the 0.x layout; on 1.1.1 it finds
it nowhere and exits 1, so 1.1.1 was read by hand with the commands above. The
script needs the 1.x layout before the chart bump to 1.x.

**Not changed.** The variant's cost stays as recorded in the chart README: the
deployed valkey has a shell, and busybox's CVEs are scanned and triaged with it.

## 2026-12-18: a failed re-attestation holds only the findings its evidence bears on (task 26.3)

**Measured first** (`data/per-digest-lifecycle-2026-12-18.md`): until
today the step "issue lifecycle, applied" applied nothing, no close, reopen
or relabel for any issue, on a day the re-attestation of any digest
failed. Over the 125 rescans since that hold was built (#189, 2026-09-09)
it fired twice, both in run 48740732431 on 2026-12-11 (attempts 1 and 2),
each time holding one action, the close of #460. In attempt 1 the one
supported digest that failed was grafana's, at its OpenVEX attestation:
every scan report the close cites was attested, and the close still waited
11 h 40 min for attempt 3. 9 of that day's 11 failed digests were OpenVEX
failures or digests no supported release points at, which no lifecycle
action reads. A close is a claim over every supported digest (Req 6.52,
6.53; #460's comment cites all seven), so a rule that needs every supported
report attested on the same day would hold every close on most days once
the catalogue grows.

**Decided** by the owner on 2026-12-18, after the second scalability
council: 1 C, the latest attested report as each platform manifest's
evidence, the narrowing to the failed digest built as its first slices; 2
no earlier report stands in for a digest not scanned completely; 3 the size
of a close comment, which names every supported digest examined, is task
26.4.

**Built** test first (track per-digest-lifecycle_20261218). The decision
runs after the re-attestation and reads its record itself
(`cmd/rescan-lifecycle --reattest-record`; a line cut off is refused by file
and line, and without the record nothing is decided). For a supported digest
whose re-attestation failed at `definition unreadable` or `scan report
attestation`, the new step "issue lifecycle, the earlier attested reports"
(`scripts/read-earlier-reports.sh`) reads the scan report attested earlier
to each of its platform manifests through
`cosign verify-attestation --type vuln --offline`, measured to need no call
to the transparency log. That report counts on a finding only where it
agrees with the day's scan, compared both ways, and, for a close, its
database is as new as the day the issue was filed (gh's `createdAt`). Where
it does not count, the issue is held, named in an
`::error::issue lifecycle: #<n> (<id>) held:` line; every other action
applies, and a close that counted an earlier report names it in its
comment. A failure at the OpenVEX document, or of a digest not supported,
holds nothing. The apply step no longer reads the record, and the summary
counts `held (evidence missing on a manifest)`. Rule R6 of
`lint-rescan-reads.sh` holds the wiring (cases 65, 65b, 65c, 65d); its run
of the apply step's jq read of the record (cases 65 to 79) is retired, held
now by `TestLoadReattestRecord_RefusesALineCutOff` and
`TestRescanLifecycle_ReadsTheRecordAndTheEarlierReports`.

**The drill**, from the devcontainer on the catalogue's live attested data,
read only (nothing attested, no issue touched): the seven supported digests
of rescan run 50299952213 and their 14 platform manifests, each manifest's
report as attested that afternoon standing in for the day's scan, and the
48 cve issues, #460 set open in the drill's copy so that one close stood to
be decided. With every digest attested, and with grafana's supported digest
failed at its scan reports and its two earlier reports read by the real
script, the tool decided the same close in both, #460 `resolved:accepted`,
the second's comment naming both earlier reports; given no earlier report,
it held #460 alone, by name. Under the rule before, both failure runs would have applied
nothing at all. Two helpers stood in for what the devcontainer cannot
reach: Sigstore's trust root read through GitHub, and a tunnel pinning
ghcr.io's address.

**Not done.** A digest not scanned completely still keeps every open issue
open, as before (the owner's answer 2: a failed scan is retried and alerted
on with the sharding of the rescan). The size of a close comment is task
26.4.

**What reads it**: the first rescan on main whose re-attestation fails,
which shows whether the read of the earlier reports verifies on a runner
and which actions the decision held.

**Added the same day** at the owner's word on #567 ("Do small followup"),
an older rule found while building the above: a digest not scanned
completely is skipped whole by the re-attestation, so none of its reports
is attested, yet the lifecycle reopened issues on its scanned manifests'
reports (`TestLifecycle_PartialScanBlocksClosesNotReopens`). Such a
sighting now holds the reopen by name, unless the report attested earlier
to that manifest reports the finding and agrees with the day's scan;
`scripts/read-earlier-reports.sh` reads those reports for a skipped
supported digest too. Its closes stay held by the partial scan, as decided
(FR-4b; slices 1.8a to 1.8c).

## 2026-12-21: the first two rescans under the per-digest hold, the track complete (task 26.3)

#567 was merged on 2026-12-19 as f7a0fed9. The two scheduled rescans on
main since, 50487225970 (2026-12-19, on b6105afd) and 50625637185
(2026-12-20, on 98a0263e), are green, the three lifecycle steps included:
the earlier attested reports, the decision after the re-attestation, and
the application. No annotation names a held action or a report that could
not be read. No signing failed in either run, so the hold itself has run in
the drill of 2026-12-18 only; the first rescan with a failed signing is
still to be read, and rows 6.52, 6.53 and 6.57 of the ledger keep saying
so. Track per-digest-lifecycle_20261218 is complete.

## 2026-12-21: a scan report is signed again when it changes, not every day (task 26.2)

**Measured first** (`data/attest-on-change-2026-12-21.md`), read from the
status issue's edit history, nothing attested for it. Every rescan signed
every tag-referenced platform manifest's scan report again, each signature
one write to Sigstore's public transparency log. Over the 16 scheduled
rescans from 2026-12-05 to 2026-12-20 the findings of an unchanged supported
digest were the same as the rescan before in 52 of 61 comparisons; the nine
changes fell on three days, each a new vulnerability reaching the images. The
attest step, which also handles the OpenVEX documents, took 10.6 of 29.2
minutes on average. One attested report read back through verification took
about 2.6 s. Not measured: the older digests a tag still reaches, and single
platform manifests, since the status joins a digest's platforms.

**Decided** by the owner on 2026-12-21, answer C: a report is signed again
when its findings change or when the signed one is 7 days old. A newer
scanner or database version alone is no change: the days' scans use different
databases, so counting it would sign nearly every report every day, as
before. Req 6.42 is reworded to say so. The price: the attested report a
consumer reads can be up to about a week old and names the scanner and
database it was made with. The image was still scanned every day since, and
the status data says so per supported digest. The main gain is fewer writes
to the transparency log, the calls that failed on 2026-12-11; the minutes
come second. Signatures, SBOMs, OpenVEX documents and SLSA provenance are
untouched.

**Built** test first (track attest-on-change_20261218).
`triage.report_max_age: 7d` in `catalogue-policy.yaml`, read by
`triage-policy.sh report-max-age`; `0d` signs on every rescan.
`scripts/compare-scan-reports.sh` compares two reports' findings whole,
reported and suppressed, then the age in UTC days. `scripts/reattest.sh`
reads the attested report once, through verification and offline, and keeps it
when it is the only one, its findings are the day's and it is younger than
the maximum. Everything else signs as before, with one line saying why: a
doubt never keeps. A kept report is recorded as re-checked: `reports_kept` in
`reattest.jsonl`, in the status data per supported digest, and in the run's
summary.

**The issue lifecycle** still decides on the day's scan, whose findings a
kept report has. For a digest whose re-attestation failed or was skipped, the
report attested earlier can now be up to about a week old. For a failed one a
close counts it only when its database is at least as new as the day the
issue was filed (task 26.3), so such a close is held until the digest's
re-attestation succeeds again. A skipped one's closes stay held by the
partial scan, as before.

**What reads it next**: the first two rescans on main after the merge. The
first shows how many reports are kept and how long the attest step takes
against the 10.6 minutes; the second reads reports the first one signed or
kept. Ledger rows 6.42 and 6.55 say until then that no rescan has kept a
report yet.

## 2026-12-21: a rescan drill without its substitute address fails validate, live (low finding F86, #577)

*Images: none (validate only). Req 7.7 and 7.10 as reworded by #575.*

**The rule.** Every option of rescan.yml's dispatch input `drill` other than
`none` has an address under `triage.drills` in `catalogue-policy.yaml`, and
every address there has its option. `lint-workflow-policy.sh` refuses either
without the other, and an address named `none`.

**The drill, on #577.** Commit 8949dd67 removed the address of `kev-synthetic`
and left the option. Validate run 50828021606 went red at the step "workflow
settings vs policy file (Req 7.10)" with `drill option 'kev-synthetic' has no
entry under triage.drills in catalogue-policy.yaml`. Commit 6d77f094 restored
it, and validate run 50828552953 on b3eee25e was green.

**Not seen live.** An address that no option offers, and an address named
`none`: the lint's own tests hold both.

## 2026-12-22: the status split by definition, on a branch of its own (task 26.1)

*Images: none (the rescan's own record). Req 6.47, 6.61, 6.62, 6.66, 6.67 and 6.68 as amended this day.*

**What was wrong.** The monthly status issue was three things at once: the
publication, the next run's memory and the log. Its body held every finding
twice, as a table and as JSON, and grew by about 12,400 characters a
definition: 86,867 on 2026-12-22 for seven definitions, where GitHub
documents 65,536. A catalogue of 100 images does not fit in one issue.

**What changed.**

- The status data is one file per definition, one per repository for what no
  definition's file holds (a removed repository's rows), and an index with
  the counts. The rescan's job `status-data` commits them to the branch
  `status-data`, one commit per run. The next rescan reads them there.
- The month's issue is a summary: the counts, at most 20 undecided findings,
  the furthest past their ceiling first, and the links.
- The page is an index and a page per definition, each drawn from that
  definition's own file.

**Tried on the live data.** The body of #479 of that day, 57 rows over seven
definitions, was split and joined again: every row and every digest came back
equal. The largest file is grafana's with 41,957 bytes, the index has 3,394.
The summary drawn from it has 2,779 characters.

**The first run after the merge** finds no branch. It reads the issue's JSON
once, commits the files, and leaves the issue as it is, because until that
commit the issue holds the only copy of the clocks. The second run rewrites
the issue as a summary.

**Two ways to lose the clocks, both closed.** An issue that is already a
summary holds no clocks; read as the previous status it would have started
every clock afresh, so it is refused by name. A month whose data was
committed before its issue existed would have started twice, the second start
dropping the rows fixed in between, so a month now starts once.

**What changes for a reader.** The branch's history is the log from now on,
in place of the closed monthly issues (the decision of 2026-12-06). The site
serves `index.json` and the files beside it, and no longer `metrics.json`.
A removed repository's findings are in its data file only, on no page.

**Not protected yet.** Nothing stops a push to the branch by hand; a ruleset
is the administrator's act. A re-run of an old rescan's commit job, after a
newer run has committed, would put the older day on top.

**What reads it next**: the first two rescans on main after the merge, the
clocks compared with the run before. The ledger says until then that no
rescan on main has run the new shape.

## 2026-12-23: the status branch takes commits from the rescan's one job alone (task 26.5)

*Images: none (the rescan's own record). Req 6.71, 9.8 and 9.9.*

**The gap.** The first rescan that wrote the branch `status-data` (run
51190707946, 2026-12-22) pushed with the workflow token and
`contents: write`. Any other job with that permission could have added a
commit with wrong data, and the next rescan would have read its clocks from it.

**Why a key.** All workflow jobs push as one GitHub App, so no ruleset tells
one from another. A deploy key, an SSH key that belongs to this repository
alone, can be named as the one exception.

**What changed.**

- The job `status-data` pushes with a deploy key, a secret of the environment
  `status-data`, which serves `main` alone. No other job may name that
  environment or that secret, and no job of the rescan has `contents: write`
  any more (rule R6 of `lint-rescan-reads.sh`).
- Two rulesets: `status-data` refuses deletion and force pushes to everyone;
  `status-data-writer` refuses creating and updating the branch to everyone
  but a deploy key. Two, because an exception covers its whole ruleset.

**What it costs.** One long-lived secret (register row M36). A repair by hand
needs the second ruleset switched off for that push, the administrator's too.

**What it does not stop.** Wrong data that the rescan itself computed. The key
can also push to other branches that no ruleset protects.

**What reads it next**: the first rescan with the key, and one push by another
writer that the live ruleset refuses. Neither has run yet.

## 2026-12-23: the status branch read on three rescans, a push by another writer refused (tasks 26.1 and 26.5)

*Images: none (the rescan's own record). Req 6.42, 6.46, 6.47, 6.61, 6.62, 6.66, 6.67, 6.68 and 6.71.*

**Three rescans on main, all green.**

| Run | Started | Code | What it showed |
|---|---|---|---|
| 51190707946 | 2026-12-22 22:50Z, by the owner | #579 | no branch: the issue's JSON read once, the branch made (c2c2bd75), #479 left as it was |
| 51325542391 | 2026-12-23 11:52Z, by the owner | #581 | the clocks read from the branch, #479 rewritten as the summary (2,837 characters), the first commit with the key (7d47036e) |
| 51349955219 | 2026-12-23 13:58Z, scheduled | #581 | the same again (bd13f1ae) |

**No clock moved.** The 57 rows of the first run equal the status of the
scheduled run before it in every field. In the second, the six undecided rows
are one day older and nothing else differs. In the third, all 57 are equal.
The page serves the branch's files unchanged, and its seven definition pages
answer.

**The one writer.** GitHub's activity list names the pusher of the first
commit `github-actions[bot]` and of the two since `mm-weber`, the deploy key's.
The daily governance check found both rulesets live as committed. At 18:24Z,
with the owner's go, one empty commit was pushed to the branch with the
administrator's access token. GitHub refused it: "Cannot update this
protected ref". The branch did not move.

**Reports kept (task 26.2, still open).** In the two runs of this day both
platform reports of each of the seven supported digests were kept and none
signed again. The attest step took 249, 245 and 272 seconds in the three runs,
against 10.6 minutes on average before the change. The first run on that
change, 51079899420 of 2026-12-22, took 641 seconds; why is not read yet.

**Not seen live.** A workflow's own token refused by the ruleset; the test
used a person's. The month's rollover in the new shape, due on the first run
of 2027-01. Rows 6.66 and 6.71 of the ledger say so.

Tracks status-record-size_20261218 and status-data-writer_20261223 are
complete.

## 2026-12-23: reports signed only on a change, read on four rescans, the track complete (task 26.2)

*Images: none (the rescan's own record). Req 6.42 and 6.55.*

**Read** from the registry: the scan time, the findings and the database
version inside the one signed report of each of the 67 tag-referenced platform
manifests.

| Run | Reports signed | Attest step |
|---|---|---|
| 51079899420, 2026-12-22 14:17Z, the first on #576 | 25 | 641 s |
| 51190707946, 2026-12-22 22:50Z | 0 | 249 s |
| 51325542391, 2026-12-23 11:52Z | 0 | 245 s |
| 51349955219, 2026-12-23 13:58Z | 0 | 272 s |

**Why the first run was no faster.** It signed 25 reports of older digests
again, of cert-manager-controller, cert-manager-webhook and grafana.
CVE-2026-37236 (`github.com/grpc-ecosystem/grpc-gateway/v2` v2.28.0, fixed in
2.29.0, CRITICAL) is in all 25 and in none of the 42 kept, and no other
finding is. So its entry in Trivy's database appeared or changed between the
versions of 2026-12-21 and 2026-12-22. Which of the two is not known: the
replaced reports are gone. No supported digest carries it.

**The time.** A run that signs nothing takes about 4 minutes in this step,
against 10.6 on average before. A run after a database change that touches
many older digests takes as long as before.

**Correction.** The entry before this one and ledger row 6.42 had the first
kept reports on 2026-12-23. They were kept on 2026-12-22: 42 of them, both
platforms of all seven supported digests included.

**Not seen live.** A report signed again for its age. The 42 reports of
2026-12-21 reach 7 days on 2026-12-28 and the 25 of 2026-12-22 the day after,
so those two rescans sign them together unless their findings change first.

Track attest-on-change_20261218 is complete.

## 2026-12-23: a close comment that stays short, applied after its evidence is committed (task 26.4)

*Images: none (the rescan's own record). Req 6.52, 6.53, 6.57 reworded, 6.72
new. Built and tested here, not yet run on main.*

**The fault.** A close or reopen comment named every digest and artifact it
rests on. With one finding in every image it passes the 65,536 characters
GitHub documents at about 95 to 160 images, the close fails, the step stops
there, and the day's later closes and reopens are not applied. At today's seven
supported digests the longest comment read had 3,305 characters (#547).

**What the rescan does now.**

1. The decision writes the whole evidence of each close and reopen to
   `evidence/<issue number>.json` beside the status data.
2. The job `status-data` commits it with the rest, in the run's one commit.
3. The job `lifecycle-apply` then posts the comment and sets the labels. The
   comment has the reason, the number of digests examined, the scanner and
   database versions, at most ten evidence lines
   (`triage.comment_evidence_lines`), how many are left out, the label, a link
   to the file at that commit and its SHA-256.

**What else changes.** One issue's failed `gh` call is named and the others
are still applied; the job is red. When the commit fails nothing is applied and
each decision is named; the next run decides again. So a failed commit now also
delays that day's closes and reopens by a day, and so does a day on which no
status is built (a KEV feed outage, say), where they used to be applied.

**Which issues close or reopen, and with which label, does not change.**

**Measured on generated data**, 1,000 digests of two manifests each: the
largest of the three comments, a close covered by six statements on every
manifest, has 4,362 characters before its link; the old code wrote 13.5
million. The evidence file of a close with 1,000 images is about 1 MB, 256 KB
gzip'd.

**Not seen live.** The job on GitHub, and a link and checksum on a real issue.
Ledger row 6.72 waits for the first close or reopen on main.

**Left for a task of its own (26.6).** The body of a new issue names every
manifest too and has the same limit at about 285 images.

## 2026-12-24: the job that applies closes and reopens, its first run on main (task 26.4)

*Images: none (the rescan's own record). Req 6.72.*

**Read:** rescan 51543466871, dispatched by the owner at 08:14Z on 845857da,
the merge of #585. All four jobs green.

- **The order.** The status commit e076ecf4 was made at 08:36:09Z. The job
  `lifecycle-apply` started at 08:36:28Z.
- **The hand-over.** The step's log, read by the owner, shows `COMMIT` as
  e076ecf44c21face81f055b6b12315c39a7a48d7, that commit. It prints the five
  issues kept open, #546, #548, #549, #550 and #554, so the decisions arrived.
- **Nothing to apply.** The commit holds no evidence file, and the state, the
  labels and the number of comments of all 48 cve issues are as before the run.

**Why the log was needed.** With nothing decided the script ends green without
a commit too, so a green job alone does not show the hand-over.

**Not seen live.** A close or reopen: its short comment, its link and its
checksum. Ledger row 6.72 and task 26.4 stay open for the first one.

## 2026-12-24: one validate run names six faults, live (low findings batch 7, #590)

*Images: none (validate only). Req 7.17 new; 1.6, 4.5, 5.9, 5.10, 7.2 and 9.18
as reworded by #588, 5.10 once more by #590.*

**The change.** GitHub stops a job at its first failed step, so one fault hid
every check behind it. Every step of validate's conventions job after the
checkout now runs although an earlier one failed, and the job stays red.
`lint-validate-steps.sh` holds the condition on every step.

**The drill, on #590.** Commit 252129ed made six faults. Validate run
51606880051 was red. Its first red step was the 4th of the 129 GitHub lists;
none of the steps after it was skipped, 11 were red in all and 118 green:

| Fault | Red step | Finding |
|---|---|---|
| `issue: n/a` in a compat decision | chart pins and compat decisions | F56 |
| another build frontend on hardened-app's first line | definition lint | F40 |
| hardened-app's three tags reversed | definition lint | F44 |
| chart.yml's declared permissions as the word `read-all` | policy file schema, workflow policy lint | F83 |
| a none proof's reason of two lines | proof lint | F61 |
| a ledger row citing a heading inside a code block | ledger lint | F89 |

The other five red steps are four lints' own tests and the Renovate fixtures.
hardened-app's build failed as well; nothing is published from a pull request.
Commit c9e53213 undid the faults, and validate run 51608981832 on it was
green.

**The price.** The red run's job took 11 min 18 s, the green one before it 11
min 42 s: a red run no longer ends early.

**Not seen live.** The exception: with a refused npm package the step that
would run the packages stays skipped. A one-word permissions block in a
workflow itself, and an exception or a statement citing a line in a code
block: the lints' own tests hold them.

## 2026-12-24: the published images of an added statement, read on both platforms (task 27.3)

*Images: grafana and cert-manager-webhook, read only; no statement recorded. Req 6.73.*

**Read:** two runs of `build.yml` on #591. Each had one drill statement, taken
out before the merge: a made-up CVE, `not_affected` with
`vulnerable_code_not_in_execute_path`.

**Run 51615086375: every manifest read.** The statement named grafana
`13.1.11-alpine3.23` and cert-manager-webhook `1.21.3-alpine3.23`. The job
"published images of added statements" listed four platform manifests, and four
legs read them, the two linux/arm64 ones on `ubuntu-24.04-arm`. All four were
green and no binary was not measured.

- **grafana**, linux/amd64 `sha256:86773a174c5f2623735b03364630f730353cd7d987595e0d075aed5910812698`
  and linux/arm64 `sha256:04dc43e5381d0c87e756a968c0a98d5a10dd66844b808621b4b7965f0a7f55da`,
  the same counts on both. The server `usr/share/grafana/bin/grafana`: 6
  advisories with listed functions present, 3 with no listed package present.
  The zipkin and the elasticsearch plugin, which Grafana ships stripped: 7
  each with listed functions present.
- **cert-manager-webhook**, linux/amd64 `sha256:99c1f819bf14f4dcae086e5f63d6c6aa71f819268b22096bf6ee369ac080c562`
  and linux/arm64 `sha256:0e42f758f8be8c0db327af47edde5173360e4ba949d3e813715e896cb1b73cc9`,
  the same counts on both. `usr/local/bin/cert-manager-webhook`, stripped,
  go1.27.5: 1 advisory with listed functions present, 1 with its package
  present and no listed function.
- **The control.** In the same run grafana's arm64 server, which keeps its
  symbol table, was read as shipped and again after `strip` and the restore
  step: 394,385 functions both ways, the two lists equal.

**Run 51621389472: the red path.** The statement named cert-manager-webhook
alone, and the arm64 leg ran with `GOFUNC_ADDRESS_SECONDS` at 0.001, a limit no
restore can meet.

- **The arm64 leg failed by name:** `ghcr.io/mm-weber/dhc/cert-manager-webhook@sha256:0e42f758f8be8c0db327af47edde5173360e4ba949d3e813715e896cb1b73cc9 (linux/arm64): usr/local/bin/cert-manager-webhook (go1.27.5): not read, gofunc-address reached its time limit of 0.001 s (Req 6.73, 6.16)`.
  Its notice counted the binary as 1 not measured.
- **The amd64 leg stayed green,** with the counts of the first run.
- **The build gate was red** with `function-read-arm64: failure`.
- **The arm64 runner's tools,** printed by the same leg: Ubuntu 24.04.5 LTS,
  GNU Binutils 2.42 (`objcopy`, `readelf`, `strip`), Docker 28.0.4, jq 1.7,
  GNU tar 1.35, and go1.27.5 after the job's own setup.

**Why the second statement named one image.** In the first run grafana's own
build leg was red at the scan gate: 17 uncovered HIGH findings (CVE-2026-97044,
-97048, -97049, -97050 and -97053, in the Go standard library and
`golang.org/x/net`). Any grafana build meets them today and this change does
not touch them. The build gate stops at a red build before it comes to the
read, so the red path was shown on an image whose build is green.

**Found on the way.** Validate stopped twice at rules about the workflow files
themselves, and both are settled in the same pull request: the pin linter's
suite counts the jobs that set up Go, and since #590 every step of the
conventions job carries the condition that lets it run after an earlier
failure.

**Not seen live.** A tag nothing is published under and a product that names
no image: the suites hold both, with the registry's two answers,
`MANIFEST_UNKNOWN` and `DENIED`, measured by hand against ghcr.io on this day.
A manifest that cannot be pulled or exported. A Go release and processor the
restore step does not know.

## 2026-12-24: a measured execute-path claim cites one report per platform (task 27.4)

*Images: none (validate only); no statement recorded. Req 6.74.*

**Built (#593).** `scripts/lint-log-anchors.sh` asks a `not_affected`
statement with `vulnerable_code_not_in_execute_path` for one cited report per
platform of each published image its products name. Such a statement is
attached to every platform manifest of its image, and until today a reading of
the linux/amd64 build could stand for linux/arm64 as well.

- **Who is asked.** A statement whose evidence kind is `govulncheck`,
  `callers` or `function-table`, recorded on 2026-12-24 or later by its own
  timestamp, read in UTC. A statement on a structural basis measures no binary
  and is not asked. An earlier statement is kept as recorded (Req 6.22).
- **What a cited report is.** One line of this log that holds the run's number
  and the heading the read of that platform manifest prints (Req 6.73), for
  the product's own repository. For a product at a version the heading's tags
  hold that version; a product without one takes any report of its repository
  on that platform.
- **Where the line stands.** In a section the statement cites, or anywhere in
  this log on a line that also names the statement's id.
- **Which platforms.** Those under `platforms:` in the definitions that
  publish the image, asked of `scripts/definition-lib.sh`.
- **Refused beside a missing report.** A product no definition publishes for a
  platform, since nothing could be asked for it.

**Read on the tree.** Six statements carry this justification, all on grafana,
recorded from 2026-07-26 to 2026-10-23, five of kind function-table and one
structural. None is asked, and the lint prints what it printed before:
`1 exception ref(s) and 16 statement citation(s) resolve to LOG.md headings`.
Before the rule's day was built, the lint did ask the four of them that name
grafana `13.1.7-alpine3.23` and refused each for linux/amd64 and for
linux/arm64, eight lines. So it reads the real statements and the real
definition.

**Rehearsed on a copy of the tree.** One made-up statement of this day, kind
govulncheck, naming grafana `13.1.11-alpine3.23` and cert-manager-webhook
without a version:

- with no report cited the lint named four, both platforms of both images;
- with the three headings of run 51615086375 written into the cited entry
  (grafana on both platforms, cert-manager-webhook on linux/amd64) it named
  one, cert-manager-webhook on linux/arm64;
- with that last heading written into a later entry, on a line beside the
  statement's id and the run 51621389472, it passed.

**Decided on the way.**

- **Only a statement's own timestamp counts,** as in
  `scripts/lint-vex-append.sh` and `scripts/lint-vex-product.sh`: the
  compiler discards the document's. A statement whose own timestamp is absent
  or cannot be read is asked, so leaving it out exempts nothing.
- **A report read later is cited from a later entry.** A published statement
  and a written entry are not edited. On the day a definition gains a
  platform, every measured statement recorded since the rule's day is asked
  for a report on it, and without this second place nothing the author may do
  would turn the lint green. It is the way out the evidence kind already has.
- **The first push of such a pull request is red at this step.** The run that
  reads the images has no number before it ran. The second push carries the
  lines. `triage/README.md` says the order of work.
- **The lint holds that a report is cited, not what it shows.** Whether the
  report bears the claim out stays with the reviewer (ADR 0007, decision 3).

**Not seen live.** No statement of a measured kind has been recorded since the
rule's day, so no pull request has met the rule. Ledger row 6.74 stays
unexercised until the first one does.

## 2026-12-24: the requirements check closed (track requirements-check_20261122, task 20.4)

*Images: none. Req 7.11; ledger rows 2.32, 2.33 and 2.35 exercised.*

**The reading.** On 2026-11-23 nine readers held the 162 criteria of that day
against the code at b8f18441: 93 held, 63 partial, 2 not held, 4 on the owner's
side. Of 131 findings one was refuted by a second reader; the rest merged into
94, F1 to F94: 4 high, 34 medium, 56 low.

**The fixes.** The owner decided F1 to F38 from 2026-11-23 to 2026-11-29, and
#452 to #471 built them. Of the 56 low ones, #454, #456, #457, #468 and #471 had
fixed four on the way (F46, F75, F78, F84) and #529 fixed F41. The other 51
followed in seven batches:

| Batch | Pull requests |
|---|---|
| 1 | #474, #478 |
| 2 | #476, #477, #480, #481, #483, #485 |
| 3 | #512, #536, #545; F67 by a track of its own, #511 to #538 |
| 4 | #565; F88 in part by #500 |
| 5 | #568 |
| 6 | #575, #577, #578 |
| 7 | #588, #590 |

**The last look.** 30 low findings still carried a status line "still open" or
"partly fixed". Four readers read them against main cb8c83bb on 2026-12-24: 28
were fixed in every part, F76 and F81 lacked one sentence each. The closing pull
request adds both and corrects the same false statements elsewhere.

**Read late.** Ledger rows 2.33 to 2.36 waited for the first release after #471,
and there had been 35 release legs since 2026-12-08. Release legs of one
definition waited for each other (2.33). Every leg's tag step was green and none
held its tags, so each tag read back the signed digest (2.35). Row 2.32's daily
check was green in the 30 rescans read since 2026-12-03.
Run ids are in the rows; the steps' conclusions, the jobs' times and their
annotations were read, not the logs.

**Not seen live.** A release that must hold its tags for a newer commit or
build (2.34), and a tag that reads back another digest (2.36).

**Kept for later,** in the track's kept-for-later.md: one component list for the
e2e harness (R1), listing the whole registry namespace daily (I1), and the
grafana chart pin, deprecated upstream (I3). Three claims that no second reader
confirmed stay listed in review.md, "Held out, unconfirmed".

## 2026-12-24: one report per platform, seen red and green on a drill pull request (task 27.4)

*Images: cert-manager-webhook, read only; no statement recorded. Req 6.74, 6.73.*

**Read:** the two pushes of #595, a drill pull request closed without a merge.
It carried one made-up statement, CVE-2026-999674, `not_affected` with
`vulnerable_code_not_in_execute_path`, and the statement's own entry with
`Evidence kind: function-table`. No vulnerability of that name exists, and
neither the statement nor its entry is on main.

**First push (2543e824): red, three reports named.** The statement named
cert-manager-webhook `1.21.3-alpine3.23` and `drill-nothing-published`, an
image no definition publishes. Its entry cited no report.

- **Validate run 51674403733** failed at two of its 132 steps. "VEX statement LOG
  citations (Req 9.18)" printed three lines, each ending in "(Req 6.74)": no
  report of the image for linux/amd64 is cited, none for linux/arm64, and of
  the second product "no definition publishes it for a platform". Its closing
  line counted 3 reports. "VEX product identity lint (Req 6.17, 6.19, 6.20)"
  refused the second product as well.
- **Build run 51674403794** read the image on both platforms green, the
  linux/arm64 leg on `ubuntu-24.04-arm`: linux/amd64
  `sha256:99c1f819bf14f4dcae086e5f63d6c6aa71f819268b22096bf6ee369ac080c562`
  and linux/arm64
  `sha256:0e42f758f8be8c0db327af47edde5173360e4ba949d3e813715e896cb1b73cc9`,
  the same counts on both. `usr/local/bin/cert-manager-webhook`: 1 advisory
  with listed functions present, 1 with its package present and no listed
  function, no binary not measured.
- **The second product in the build.** The job "published images of added
  statements" named it in a notice, "names no image this catalogue publishes,
  so nothing is read for it: not measured (Req 6.73)", and stayed green.

**Second push (5bf835cd): green.** The entry gained one line per platform,
each with the number of the build run above and the heading of its leg, and the
second product left the statement. Validate run 51676349877: all 132 steps green.

**How the headings were read.** The summary page of a run cannot be opened
from the devcontainer. Each heading was put together from the leg's name,
which carries the image, its tag and the platform, and the leg's notice, which
carries the repository and the manifest's digest. The two digests equal those
in the registry's index for the tag, read with crane on the same day.

**Between the two pushes, on a copy of the tree.** With the linux/amd64 line
alone the lint named linux/arm64 and counted 1 report.

**Not seen live.** A statement of a real triage decision: the six in the tree
predate the rule's day. A product without a version, and a report cited from a
later entry beside the statement's id: the suite holds both
(`scripts/lint-log-anchors_test.sh`, cases 10e and 10r).

## 2026-12-25: twelve ledger rows before the cut, the owner's decisions (task 28.2)

*Images: none; the ledger alone. Req 7.11.*

**Read:** `scripts/lint-live-evidence.sh --cut` on main b2bdbeee. Twelve rows
still said `awaiting:`, so the check task 12.1 asks for before the cut failed
twelve times. Req 7.11 admitted one reason that passes the cut, harm to
consumers, and no row used it.

**The owner's word, 2026-12-25:** 4.9 "not a blocker, a new repo might not even
track valkey"; 3.15 "ignore, remove"; 2.28 "remove"; the others "make it happen
or scratch it". Asked whether to build a third kind of reason or to strike the
cut check from task 12.1, the owner took the third kind. #598 specified it with
three questions, each drafted to its recommendation, and was merged without a
comment, so the drafts stand: a carried row cites this entry, it starts in the
successor's ledger as `awaiting:` its event, and the rows the owner did not name
are split as below.

**Decided, row by row.**

| Row | Waits for | Decision | Why |
| --- | --- | --- | --- |
| 2.26 | a release-time scan that leaves a platform manifest without a report | carried | Inducing it needs a failure switch in the release path of `build.yml`, which design Decision 13 does not allow |
| 2.28 | the successor's first daily proof under `release.provenance: required` | carried | The event lies behind the cut, by task 12.1's own text |
| 2.31 | a pull request or a push to main that takes a published pair out of the tree | shown live | Drill #599, the entry below |
| 2.34 | a release leg that must hold its tags | carried | Inducing it takes two merges to one definition within one release run, each a real rebuild published |
| 2.36 | a tag that reads back another digest than the signed one | harm to consumers | Inducing it moves a published tag to a digest the catalogue did not sign, for every pull by tag in that moment |
| 3.13 | a daily re-verification that cannot read an origin after its retries | carried | An upstream's outage; a switch for it would be a code path production does not take |
| 3.15 | the owner dismissing a real vulnerability alert with a reason | carried | An owner action on a real alert, which the owner leaves |
| 4.9 | a daily rescan on a day a compat review-by date has passed, the next valkey's 2027-03-20 | carried | A date in 2027 |
| 4.10 | a day a compat decision cannot be read | carried | Inducing it needs a `chart.yaml` on main that does not parse, or a switch |
| 6.64 | a day a digest's scan fails | carried | A failure of the scanner or the registry on the daily run; no switch induces one |
| 6.65 | a day a reopen is held for missing evidence while a finding with a closed issue is reported | carried | Two rare events on one day |
| 6.72 | the first close or reopen on main after task 26.4 merges | still waiting | Task 26.4 is open here and closes with that event; task 12.1 runs after it |

**The check.** `scripts/lint-live-evidence.sh` reads a third kind of reason,
`carried to the successor: <event>`. It passes with `--cut` and without it, and
it is asked for a LOG heading that resolves, as an exercised row is. Built test
first: cases 29 to 31 of its suite, and cases 15, 16 and 21 reworded for three
kinds. `awaiting:` is as it was: allowed until the cut, failed by `--cut`.

**After it.** The ledger holds 191 criteria: 179 exercised, 1 defect and 11
unexercised, of them nine carried, one marked as harm and one waiting.
`scripts/lint-live-evidence.sh --cut` fails on row 6.72 alone.

**Seen live.** Validate run 51826192556 on #601 (commit dfc073df): all 132
steps green, among them "live-evidence ledger covers every criterion (Req
7.11)" and the suite's step. It is the first live run of the check over
carried rows.

**Not done by this.** No criterion is retired, and a carried row counts as
unexercised. The five rows that would need a failure switch first (2.26, 3.13,
4.10, 6.64 and 6.65) got none.

## 2026-12-25: a published pair leaves the tree, seen red and green on a drill pull request (task 28.3)

*Images: hardened-app, the `image:` line of its definition, on a branch only;
nothing released, nothing published. Req 2.31.*

**Read:** the four pushes of #599, a drill pull request closed without a merge.
Its branch `removed-pair-drill` stays, as `violations-drill` (#323) and
`arm64-function-read-drill` (#595) did. Req 2.31 is held by
`scripts/lint-removed.sh` in validate since 2026-12-01 and had not fired live.

| Push | What it changed | Validate | What it showed |
| --- | --- | --- | --- |
| 44bc7b30 | `image/hardened-app/image.yaml` names `ghcr.io/mm-weber/dhc/hardened-app-drill` | run 51810544831, red at one step of 132 | Rule V1: "image/hardened-app/ published ghcr.io/mm-weber/dhc/hardened-app in the base and no longer does; add an entry with that definition and repository to the removed list" |
| d803634f | that pair entered in the `removed` list of `catalogue-policy.yaml` | run 51812726405, 132 steps green | With its entry the pair may leave |
| f29054ad | the `image:` line back with the entry kept; the entry of `drill-app` dropped | run 51814292763, red at one step of 132 | Rule V3: "the removed list has an entry for image/hardened-app/ and ghcr.io/mm-weber/dhc/hardened-app, a pair the tree publishes; drop the entry". Rule V2: "the base's entry for image/drill-app/ and ghcr.io/mm-weber/dhc/drill-app is gone from the removed list; an entry leaves only when the pair is published again" |
| 40c5baf0 | the policy file back as main has it | run 51815865312, 132 steps green | No difference to main left |

**The step.** Both red runs failed at "published pairs leave recorded, published
VEX claims stay, compat review dates move with a decision (F8, F17, F23)" and at
no other step. Every other check was green on all four pushes, the build and the
end-to-end test of hardened-app on the first two included. A pull request
publishes nothing: every release step of `build.yml` runs on `refs/heads/main`
alone.

**Why the `image:` line and not a deleted directory.** Rule V1 counts both. On a
copy of the tree a deleted directory also failed `scripts/lint-compat.sh` in
the same step ("deploys: names cert-manager-cainjector, but
image/cert-manager-cainjector/image.yaml does not exist"), so the step would
have stayed red with the entry in. The changed line trips rule V1 alone.

**How it was read.** Step results and failure annotations through GitHub's API;
run logs cannot be opened from the devcontainer.

**Not seen live.** The comparison on a push to main with a pair leaving: every
push to main since 2026-12-01 ran it with none leaving. A base that cannot be
read, and a main that was rewritten: `scripts/base-tree_test.sh` and the step's
own lines hold those.

## 2026-12-25: a cve issue's body within GitHub's limit, and a refused issue that stops nothing (task 26.6)

*Images: none (the rescan's own record). Req 6.3, 6.56 reworded, 6.75, 6.76
new. Built and tested here, not yet run on main.*

**The fault.** The row "Affected images" of a new cve issue named every platform
manifest in full. With one finding in every image the body passes the 65,536
characters GitHub documents at about 285 images. The filing step looped over
`gh issue create`, so the first issue that failed ended it: the later ones were
not filed, and the next day met the same issue first. At today's seven
definitions no body is near the limit (#547, five images: 1,896 characters).

**What the rescan does now.**

1. The row names each affected repository once, sorted, without tag or digest.
2. The whole body is held to 60,000 bytes. Names that do not fit are left out
   from the end, and a second row, `Images left out`, counts them.
3. An issue with such a row that closes on absence is graded `resolved:absent`,
   with the count in its comment and evidence file. The images left out are not
   named, so their SBOMs cannot grade it.
4. `scripts/file-cve-issues.sh` files the issues, each body as a file. One that
   is not opened is named by its finding's id, the others are still opened and
   the step is red. A later rescan that still reports the finding files it.
5. The summary reads "new CVE issues filed: N of M built". It used to print how
   many were built.

**What does not change.** Which findings get an issue, its title and labels.
The reporter's JSON keeps every platform manifest, which the Grype step scans.
A close on coverage, and the grade of every issue filed before: its row of tags
or digests is read as it was.

**Measured on generated data**, two manifests per image and repository
references of 44 characters: 1,000 images give a body of 46,600 bytes where it
was 236,600. 1,291 images still fit, 59,986 bytes. At 1,500 images 1,290 are
named and 210 left out, 59,974 bytes.

**Not seen live.** An issue filed through the script, and the later close of one
whose row holds names only. Ledger rows 6.75 and 6.76 wait for them. A cut list
and an issue GitHub refuses are proved by test alone.

## 2026-12-26: a cve issue's title names each image without its digest (task 26.6.7)

*Images: none (the rescan's own record). Req 6.3. Built and tested here, not yet
run on main.*

**The fault.** The rescan scans each platform manifest by its digest, and the
title cut such a reference at its first colon, which leaves `@sha256` on the
name. #547 is titled "CVE-2026-97047: HIGH in cert-manager-cainjector@sha256,
cert-manager-controller@sha256, cert-manager-webhook@sha256, +2 more". The
title's test used tags only, so it never saw the form the rescan uses.

**What the rescan does now.** The title is made from the repository names of the
row "Affected images". The images of #547 give "CVE-2026-97047: HIGH in
cert-manager-cainjector, cert-manager-controller, cert-manager-webhook, +2 more".

**What does not change.** The body, the labels and which findings get an issue.
Titles already filed stay as they are; the rescan reads no title.

**Recorded, not built.** The step that fills in the EPSS and KEV cells of open
issues stops at its first refused edit. That is documented behaviour and a later
run repairs it; changing it is task 26.8.

**Not seen live.** The next cve issue a rescan files shows the title.

## 2026-12-26: the catalogue's own name held on every pull request, seen red and green on a drill pull request (task 29.2)

*Images: none (the repository's own checks). Req 7.18. Built with #605; the
drill is #606, closed without a merge.*

**The gap.** `catalogue-policy.yaml` declares the catalogue's two names: its
source repository (`verification.provenance.expectations.source_repository`)
and its registry namespace (`verification.registry`). Twenty-five lines repeat
one of them and no step of a pull request read them: in the policy file the
two signer identities, the builder identity and the unsigned control digest,
and in each of the 7 definitions the home address, the bug-report address and
the source annotation. A copy renamed by hand could leave one behind and learn
of it at a release or in the daily verification.

**What validate does now.** The step "the catalogue's own name agrees in the
policy file and every definition (Req 7.18)" runs
`scripts/lint-catalogue-name.sh`. A place agrees when it is the declared
repository or starts with it and a slash (the control: the namespace and a
slash), so `.../dhc-pipeline-copy/...` does not agree with `.../dhc-pipeline`.
A fault is named by its file and the line of its value. The script refuses the
run (exit 2) when a declared name is not there as text or a file does not
parse, and then gives no verdict on the places it could read.

**The drill, #606.**

| Push | What it changed | Validate | What it showed |
| --- | --- | --- | --- |
| ec040c66 | the re-attester's identity (line 248) names `https://github.com/mm-weber/dhc-pipeline-copy/.github/workflows/rescan.yml@refs/heads/main`, a repository that does not exist; the verification files rendered again | run 51932885356, red at one step of the 135 GitHub lists | the new step, with the annotation at `catalogue-policy.yaml` line 248: "signer identity verification.roles.re-attester.identity '…' names a repository other than the declared source repository 'https://github.com/mm-weber/dhc-pipeline'" |
| 557d1dd5 | the identity back, rendered again | run 51934510670, 135 steps green | the tree is that of #605 at ed608d01 again |

The renderings' drift check was green in the red run. With the files rendered
again, as a rename by hand leaves them, no other step read the line.

**Decided while building.** A key that is written and holds no text (a list, a
map, no value) is a fault of that place, by file and line; a key that is not
written is not judged. Example: `identity: [https://github.com/acme/catalogue/…]`
is named at its line with the words `is no text`. The plan had no case for it;
without one such a value ended in a Python trace.

**Not seen live.** The builder identity, the control digest, a definition's
three addresses, a place that holds no text and a run that could not judge are
held by the 21 cases of `scripts/lint-catalogue-name_test.sh` alone.

**Next.** Task 29.3, the rename command, and with it ledger rows 7.19 and 7.20.

## 2026-12-26: a copy takes its own name in one run, rehearsed on a copy of this tree and on a drill pull request (task 29.3)

*Images: none (the repository's own files). Req 7.19, 7.20. Built with #610; the
drill is #609, closed without a merge.*

**The gap.** `catalogue-policy.yaml` declares the catalogue's two names, its
source repository and its registry namespace, and other tracked files repeat
them: the definitions' `image:` lines, the rendered policies, the chart
values, the Go module paths, `renovate.json5`, the Kyverno fixture. A copy
wrote each by hand (register rows M21 and M22 named two of those files), and
a spelling it missed showed at a release, in a daily check, or never.

**The command.** `scripts/rename-catalogue.sh <owner>/<repository> <registry
namespace> [root]` reads the two former names from the policy file and writes
the new ones in one pass over the bytes of every tracked file. It writes the
repository in an address, in a Go module path, bare, before `.git` and in the
address of its pages, and the namespace's path behind its host, behind a host
with escaped dots, without a host and percent-encoded. It leaves the files
`records-and-fixtures.yaml` names, the address of a past event (a run, a pull
request, an issue, a commit, an advisory), a code owners file, a longer name
that only begins with a former one, and in the policy file the repository of
each entry of the removed list. Before anything is written it refuses a root
with an uncommitted change and a name it cannot write safely (exit 2). Where a
line still holds a former name in a spelling it does not write, it writes
everything else, names that line by file and line and ends with 1 (Req 7.20).
`scripts/rename-catalogue_test.sh` holds 16 cases, each seen failing first,
and validate runs the suite.

**The list.** `records-and-fixtures.yaml`, 13 entries that name 650 of the 921
tracked files. It was measured before it was written, on two renamed copies of
the tree with a throwaway prototype. With the records alone left,
`scripts/lint-vex-product_test.sh` and `scripts/provenance-real_test.sh`
failed: the first holds the namespace on purpose in spellings a check must
refuse, the second verifies recorded statements signed for the name they
hold. So the shell suites and `scripts/testdata/` are left too. The Go tests
are written, because they import the module path. Four test files of the
rescan tool got fixtures of their own first (c829c911): their counts of names
and bytes had been worked out for a namespace of 20 characters, and on a
renamed copy four tests failed, for example `report_test.go:649: 1500 images:
row has 1164 names, want 1290`.

**The rehearsal.** A copy of the tree at 89d9064e, renamed to
`mm-weber/dhc-pipeline-copy` and `ghcr.io/mm-weber/dhc-copy`: exit 0, `left as
written: 650 file(s)`, `past events: 24 address(es)`, `removed list: 1
repository(ies)`, `wrote 63 file(s)`. Then every step of validate's three jobs
was run on the copy in its order, 145 steps. One step was left out, the one
that verifies the Renovate validator's signature: its trust root cannot be
reached from the devcontainer.

| Result | Steps | Which |
| --- | --- | --- |
| exit 0 | 141 | every suite and lint, the tests of both Go modules, the renderings' drift checks, the link check |
| not run | 2 | "active-set coherence and scope" and "published pairs leave recorded, published VEX claims stay, compat review dates move with a decision" need a pull request's base; the drill ran them |
| exit 1, a copy's own part | 1 | "VEX product identity lint (Req 6.17, 6.19, 6.20)": the 21 identifiers of the 12 statements the command left name the former repositories |
| exit 1, the devcontainer | 1 | "go.mod and go.sum are what go mod tidy would write" in `test/`: Go's download host cannot be reached here. The same on the tree as it is, and green on the drill |

**What holds each place.** On the copy renamed by the command at 9b0f9d9d one
place at a time was set back to the former name, and the check said to hold it
was run. The two later changes to the command touch none of these places.

| Place set back | Check | Result |
| --- | --- | --- |
| a definition's `image:` line (`image/valkey/image.yaml:4`) | `lint-definition-registry.sh` | exit 1, names the file |
| a rendered policy (`policies/verify-catalogue-images.yaml:12`), the README's block (`README.md:87`) | `render-verification.sh --check` | exit 1, names the file |
| a chart's repository (`chart/grafana/config/values-hardened.yaml:13`) | the chart rendered, then `kyverno apply policies/restrict-registries.yaml` | exit 1, names the resource `default/Deployment/dhc-grafana`, not the file |
| `renovate.json5` lines 241 and 257 (`matchStrings`), line 545 (`matchPackageNames`) | `test/renovate/managers.test.mjs` | exit 1, names the expectation that failed, not the line |
| `renovate.json5` line 396 (`matchDepNames` of the cert-manager group) | the same | exit 0: nothing holds it |
| the Kyverno fixture (`policies/tests/resources.yaml:16`) | `kyverno test policies/tests/` | exit 1, `good-pod`: `Want pass, got fail`, not the line |
| a signer identity (`catalogue-policy.yaml:245`), the control (line 279), a definition's home address (`image/valkey/image.yaml:111`) | `lint-catalogue-name.sh` | exit 1, file and line |
| a Go module path (`triage/rescan/go.mod:1`) | `go vet ./...` | exit 1, no name |
| `NOTICE:35` | none | nothing holds it |

Register rows M21 and M22 carry what this shows for their two files.

**Req 7.20, induced.** On a copy, two lines were written behind `docs/lanes.md`
before the rename: one with the namespace in a lower-case escape, as
`scripts/lint-vex-product_test.sh:266` has it, and one with the repository's
address as JSON may write it, each slash behind a backslash. The command at
89d9064e ended with 1 and named `docs/lanes.md` lines 1311 (the namespace) and
1312 (the repository). Its last line said `2 line(s) still name a former
name, each named above, and the 63 file(s) the run wrote stay written`. The
two lines kept their bytes, and the policy file declared the new names.

**The drill, #609.** A draft pull request whose tree the command renamed.

| Push | The command | Validate | Build and e2e |
| --- | --- | --- | --- |
| eb3199b5 | at 9b0f9d9d, 76 files written | run 51963175424: 135 of 136 steps green, red at "published pairs leave recorded, published VEX claims stay, compat review dates move with a decision (F8, F17, F23)" | build run 51963175347: "published images of added statements" red for the same claims, `build grafana` red at the scan gate, 6 builds green. e2e run 51963175433: cert-manager, grafana and valkey red, hardened-app green |
| 448f0e6a | at 89d9064e, 63 files written | run 51967529258: 134 of 136 steps green, red at that step and at "VEX product identity lint (Req 6.17, 6.19, 6.20)" | build run 51967529241: "published images of added statements" green, the rest as before. e2e run 51967529239: as before |

**What the first push found.** The command had pointed three records of what
was published under the former name at the new one. The 12 statements under
`triage/vex/`: `lint-vex-append: the claim CVE-2026-42151 about
pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana is changed
(product @id); a published claim stays as it is`. The one entry of the policy
file's removed list: `lint-removed: the base's entry for image/drill-app/ and
ghcr.io/mm-weber/dhc/drill-app is gone from the removed list`. And the one
entry of `triage/revocations.yaml`, which no check named; the diff showed it.
A statement pointed at another repository is a verdict about an image nobody
analysed. The statements and the revocation record stand on the list since
d58f9c79. The removed list stands in the file the command must write, so the
command itself leaves the `repository` of each entry under `removed` (case 16,
8b70ffdc and 0e8a96d5).

**What is red on the second push.** Three things, each a person's part of a
rename, each in the manual's section for a copy.

- The removed-list step names the 7 pairs the base published, for example
  `lint-removed: image/valkey/ published ghcr.io/mm-weber/dhc/valkey in the
  base and no longer does; add an entry with that definition and repository
  to the removed list`. A rename that arrives as a pull request records them;
  a copy's first commit has no base.
- The product lint names each statement the command left, for example
  `CVE-2026-42151 product
  'pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana' declares
  repository 'ghcr.io/mm-weber/dhc/grafana', but 'image/grafana/image.yaml'
  publishes 'ghcr.io/mm-weber/dhc-copy/grafana'`. A copy deletes the former
  catalogue's statements and decides its own findings.
- The e2e jobs of cert-manager, grafana and valkey fail at "run e2e suite".
  Their charts pin digests under `ghcr.io/mm-weber/dhc-copy`, where nothing was
  ever published: an anonymous reader gets 403 for
  `ghcr.io/mm-weber/dhc-copy/valkey` and 200 for `ghcr.io/mm-weber/dhc/valkey`.
  The jobs' logs were not read.

**Not the rename's.** `build grafana` failed the scan gate on both pushes with
17 HIGH findings of CVE-2026-97044, CVE-2026-97048, CVE-2026-97049,
CVE-2026-97050 and CVE-2026-97053. None has a statement or an exception on
main, and issues #546, #548, #549, #554 and #550 are open. The spec expected
the link check red; it stayed green, because it reads relative links and
anchors alone.

**Not explained.** `e2e hardened-app` was green on both pushes although its
chart pinned `ghcr.io/mm-weber/dhc-copy/hardened-app`, which the registry does
not hold.

**Decided while building.** Each for a fault seen; the plan's deviations log
has them with their examples. The address of the repository's pages is
written. A root with an uncommitted change is refused, so `git restore .`
takes any run back whole. A namespace on another host, with a path of one
part, a capital letter, a dot, a tag or a digest is refused:
`ghcr.io/globex/hardened:1.0` had turned an image line into
`ghcr.io/globex/hardened:1.0/alpha` with exit 0. A name that stays is no
former name. A code owners file is never written: a team's handle,
`@acme/catalogue`, had been written as a repository.

**Not covered.** The repository before `.git.bak` is written as before `.git`.
The address of the pages before `.html` is left, and one in capitals or with a
slash escaped three times is not found. A tracked symbolic link is followed
(none is tracked). The bare project name `dhc-pipeline` (41 lines, for example
`scripts/compile-vex.sh:277`) and the owner's name alone are neither of the two
names and stay. A policy file that is not UTF-8 ends the run in python3's own
error before anything is written.

**Next.** Task 12.1 reads this entry for a copy's first commit. Steps 6 and 7
of RFC 0003's proposal are in no task yet.

## 2026-12-26: the scanner decides what counts as repaired, no version is compared (task 26.7)

*Images: none (the rescan's own record). Req 6.56 reworded, 6.78 new. Built and
tested here, not yet run by a rescan.*

**The fault.** When a finding is gone from every report, the rescan closes its
issue and says whether the images were repaired. It compared version numbers
itself, against one fix chosen by the version the issue recorded, and erred both
ways. Recorded `stdlib` v1.27.4, fixed in 1.26.12 and 1.27.5: an image at
go1.26.12 read as not repaired. Recorded v1.26.11, same fixes: an image at
go1.27.4 read as **repaired while still affected**. No wrong label of the second
kind is known among the closed issues.

**What the rescan does now.**

1. For each platform manifest of the issue's images it writes a small document:
   the versions found, and beside them the control, the version the issue
   recorded.
2. The scanner answers 13 known questions first (`triage/control-pairs.cdx.json`).
   One answer other than recorded, and nothing it says that day is read.
3. It is then asked about each document, with the run's database, at every
   severity.
4. `resolved:fixed` only when the finding is still reported on every control and
   on no version found. Otherwise `resolved:absent`, with the reason.
5. A missing answer grades nothing: the issue stays open, held by name, and the
   next run decides.
6. The evidence file (`schema_version` 2) holds each document as asked, so anyone
   can ask again ([the manual](../docs/user-manual.md#what-resolvedfixed-rests-on)).

**Run on real data**, by hand, with Trivy 0.77.0 and its database of
2026-12-26T07:15:28Z: the bodies of #547 and #550 and the ten SBOMs of #550's
manifests, downloaded without a signature check. The day's scan reports were
made silent by hand, so that both issues close.

| Images | #547 (CVE-2026-97047) | #550 (CVE-2026-97053) |
| --- | --- | --- |
| as they are | `resolved:absent`, still reported on `stdlib` and `golang.org/x/net` | `resolved:absent`, still reported on go1.26.11, go1.27.3 and go1.27.4 |
| Go's version raised in the SBOMs to 1.26.12 and 1.27.5 | `resolved:absent`, `golang.org/x/net` v0.62.0 and v0.63.0 still reported | `resolved:fixed` |
| the same, one answer to #550 taken away | as above | held, the manifest named |

**Found while building.** A `+` in a package URL can also be written `%2B`. Of
two components that are the same version in the two spellings, the scanner
answers for one and is silent on the other, which would have read as repaired.
Eight of 757 package URLs in those SBOMs hold `%2B`. A version's `+` is now
always asked as `%2B`.

**Limits.**

- Versions are read for Go, apk and npm. A package of another kind, or a version
  in a spelling not proven by a known question, shows no fix.
- The label does not say that every image was changed. If the database stops
  listing one of several affected versions while an issue is open, an image that
  always held it reads as not reported.
- The answer is that day's database. None is kept, so a later reader asks theirs.

**Not seen live.** The known questions on a scheduled rescan, and the first close
graded this way (ledger row 6.78). A control gone silent, a version not read and
a held close are proved by test, the held one also in the run above.

## 2026-12-26: the positions a new catalogue starts with, rehearsed on copies of this tree (task 31.2)

*Images: none (the repository's own files). Req 7.7, 2.28, 9.19, 9.12, 9.13.
Step 6 of RFC 0003's proposal and its open question 2; conductor track
seed-positions_20261226, specified with #611.*

**The question.** RFC 0003 named three positions a copy of
`catalogue-policy.yaml` inherits without their reasons, `release.provenance`,
`release.fail_closed` and `consumers.gating`, and proposed a second file, a
seed, with the positions the product stands for.

**The answer, from decisions already taken.**

| Switch | Here | A new catalogue | Decided where |
|---|---|---|---|
| `release.provenance` | `report` | `required` | design Decision 15; the owner's call of 2026-10-28 for the successor (task 12.1) |
| `release.fail_closed` | `false` | `false` | design Decision 6, option A |
| `consumers.gating` | `false` | `false` | design Decision 10 |

One value differs. This repository stays at `report`: the digests it released
before 2026-11-18 carry no provenance statement and none can be attested
after the fact (`SECURITY.md`, "SLSA Build level"). On this day the status
issue #479 (rescan run 51953877636) read "21 of 21 supported digests and
platform manifests carry an admissible SLSA provenance attestation (mode
report, Req 2.29)".

**What was written.** No second file. Each of the three switches says in its
comment which position a new catalogue starts with and why. The comments of
five switches recorded a drill with its run (`fail_closed`, `publish_policy`,
`page`, `provenance`, `kev_ceiling`); each now names the ledger rows that hold
the run. The file's parsed content equals what it was: no value changed. The
manual's section for a copy names the provenance mode as the fifth thing a
person sets.

**The rehearsal.** Three copies of main 57512cf8, the tracked files alone,
each run through every step of validate's three jobs in the devcontainer: 145
steps. The step "renovate validator signatures" was left out, since its host
cannot be reached from there.

| Copy | exit 0 | not run | exit 1 |
|---|---|---|---|
| unchanged | 143 | 2 | 0 |
| `release.provenance: required`, then `scripts/render-verification.sh` | 143 | 2 | 0 |
| `required`, `release.fail_closed: true`, `consumers.gating: true`, rendered | 141 | 2 | 2 |

The two steps not run need a pull request's base: "active-set coherence and
scope (Req 1.16, 1.18, 1.19)" and "published pairs leave recorded, published
VEX claims stay, compat review dates move with a decision (F8, F17, F23)".

On the second copy `scripts/render-verification.sh --check` first named
`policies/verify-catalogue-images.yaml`, `README.md` and
`docs/user-manual.md` as differing from their rendered form. The rendering
wrote 17 lines and took 4 away; the policy gained the attestation
`provenance` and the rule whose message is "no SLSA provenance attestation
from the releaser with the five declared values (Req 2.28)", and the check
passed. `scripts/release-policy.sh . check` printed `release-policy:
public=true fail_closed=false publish_policy=on-change page=true
provenance=required schedule="47 4 * * *" 2 platform(s): linux/amd64,
linux/arm64`.

**What the third copy found.** Two steps were red, both suites of this
repository and neither a script they test:

| Step | Result | First line |
|---|---|---|
| vex-portability block unit tests (Req 9.12) | 1 case failed | `FAIL exit` |
| consumer-smoke unit tests (Req 9.13) | 8 cases failed | `FAIL good day` |

Each suite copies the live policy file into its sandbox and its cases assume
that `consumers.gating` is off. With the switch on, the script under test did
what the switch asks: `::error::vex-portability: smoke
ghcr.io/acme/dhc/grafana@sha256:aaaa: CVE-2026-2002
(pkg:apk/alpine/libssl3@3.5.7-r1) suppressed by trivy is reported by grype
(consumers.gating is true)`. So a catalogue that turns the switch on, which
the policy file calls a fork switch, would have found validate red at both
steps. `release.fail_closed: true` turned no step red.

**The correction.** Each of the two suites now sets its sandbox copy of the
policy file to `gating: false` right after the copy, and stops by name when
no single such line is there. No case was removed or changed. With the live
switch off and with it on, `scripts/vex-portability_test.sh` passes its 15
cases and `scripts/consumer-smoke_test.sh` its 65.
`scripts/portability-step_test.sh` (33 cases) and
`scripts/vex-consumer_test.sh` (52), which copy the policy file too, pass
in both places unchanged.

**After it.** A fourth copy, of main 57512cf8 with the track and the
correction, all three switches strict and rendered, run alone through the
same 145 steps: 143 exit 0, 2 not run, none exit 1. `scripts/release-policy.sh . check` printed
`release-policy: public=true fail_closed=true publish_policy=on-change
page=true provenance=required schedule="47 4 * * *" 2 platform(s):
linux/amd64, linux/arm64`.

**A detour, not a finding.** The three copies ran side by side. On the third
the step "rescan reads lint unit tests" failed once: its case R6 checks that
no `sleep 30` it started is left running, and saw the two other runs' own
("pid(s) 196907 196909"). Run again alone on that copy it passed, "all
lint-rescan-reads tests passed"; the table counts that run.

## 2026-12-27: a version the scanner no longer lists is not read as repaired (task 26.9)

*Images: grafana's SBOMs, read only; no triage decision. Req 6.79, 6.56, 6.78.*

**Before.** An issue records one version per package, its images hold several.
#550 (CVE-2026-97053) records Go v1.27.4; grafana also holds go1.26.11 and
go1.27.3. Had the database stopped listing go1.26.11 while grafana kept it, #550
would have closed `resolved:fixed`, though nobody touched it.

**Now.**

1. Every rescan asks the scanner, for each open cve issue, what its close would
   ask, and keeps each version it reports in `seen-versions.json` on the status
   branch.
2. A version on that record that an image still holds and the scanner no longer
   lists shows no fix: `resolved:absent`, with the day it was last reported.
3. An issue whose record does not cover its whole open time shows no fix either:
   the five open on the first run (#546, #548, #549, #550, #554), a reopened one,
   and one the scanner was not asked about in full for more than 60 hours.
4. A record that cannot be read holds each close that would read fixed.

**Run on real data**, by hand, with the command and `scripts/control-check.sh` as
built, Trivy 0.77.0 and its database of 2026-12-27T07:16:26Z: grafana's two real
SBOMs, downloaded without a signature check, and the real bodies of #550 and
#554. Made up: three days of scan reports, on the third go1.27.3 raised to
go1.27.5 with go1.26.11 kept, and #554 filed again as #900 after the first day.

| The third day | #550 (CVE-2026-97053) | #900 (CVE-2026-97050) |
| --- | --- | --- |
| the record as the two days before left it | `resolved:absent`, go1.26.11 still reported | `resolved:fixed`, the scanner never listed go1.26.11 for it |
| go1.26.11 put on #900's record by hand | as above | `resolved:absent`, "no longer lists it: go1.26.11 (…; reported until 2026-12-28)" |
| the record damaged, or none handed over | as above | held, no record written |

**Found while building.** Three ways to a wrong `resolved:fixed` that the
specification had left open, each reproduced by test and closed: days on which
an image was not asked about, a record put back from weeks ago, and an image
rebuilt on a newer Alpine that keeps the affected package version. The last is a
precaution: every published build looked at says `alpine-3.23`, so it waits for
the move to 3.24.

**The 60 hours against the past.** Of the gaps between successful rescans on
main since 2026-07-23 (174 runs) the longest is 55 hours, 2026-12-03 to
2026-12-05, around a failed run. None is over 60. A green run does not show that
every image was asked about, so this is a lower bound.

**Limits.**

- A version reported only on the day a finding first appears, or on one missed
  day, and listed no more after it, is not on record.
- After more than 60 hours without a full asking an issue never reads
  `resolved:fixed`, whatever was repaired.
- An issue closed on a statement reads neither the answers nor the record, also
  for its images without a statement. An image or a package the issue does not
  name is not asked. Both are older rules and are left to a follow-up.
- A version replaced after the database stopped listing it still reads
  `resolved:fixed` (the owner's choice of 2026-12-27).

**Not seen live.** The changed rescan has not run (ledger row 6.79).

## 2026-12-27: the notice on each Go binary names every advisory, read live on a drill pull request (task 30.2)

*Images: grafana, read only; no statement recorded. Req 6.77.*

**Before.** The notice counted the answers and named hand-written advisories
alone. For grafana's server it said `6 listed functions present` and named
`x_DHC-2026-137181`; which other five was in the job summary, which GitHub's
API does not give out.

**Now.** `scripts/go-function-notice.sh` names every advisory with its aliases
and answer, for the published images and for a pull request's own build. The
same notice goes on with, for example, `GO-2026-7051 (CVE-2026-97044): listed
functions present` and `GO-2026-5932: no listed package present`.

**Seen live** on #612, a drill pull request closed without a merge, with one
made-up statement (CVE-2026-999674) naming grafana `13.1.11-alpine3.23`. Build
run 52017209574 read both platforms green and printed six notices. Read back
through the API, each names what its report holds, compared by identifier,
aliases and answer: 9 of 9 for the server, 7 of 7 for the zipkin plugin and 7
of 7 for the elasticsearch plugin, on linux/amd64 and on linux/arm64. The
longest had 815 characters. The report's rows were printed by a second reader
in the same step, on that branch alone, because the job's log could not be
downloaded where the comparison ran.

**The limit, measured in the same run.** A message of 4,000 characters arrived
whole; one of 4,200 arrived with its first 4,096 and no sign of the cut. So the
script holds a notice to 4,000 bytes and counts what it leaves out.

**A notice that cannot be written is red** in both places (the owner's choice of
2026-12-26). The price: a fault in the notice can hold up an image that is fine.

**Red there by design, and not this change's:** validate, because the made-up
statement cites no report (Req 6.74); `build grafana` at the scan gate, with 17
HIGH findings of CVE-2026-97044, CVE-2026-97048, CVE-2026-97049, CVE-2026-97050
and CVE-2026-97053, whose issues #546, #548, #549, #554 and #550 are open.

**Not seen live.** A notice that leaves advisories out: about 60 rows fill one,
and the longest report known has 42. A notice that cannot be written. Both are
held by `scripts/go-function-notice_test.sh`.

## 2026-12-27: a new cve issue names the release it was filed for (task 30.3)

*Images: none (the rescan's own record). Req 6.75. Built and tested here, not
yet run on main.*

**Before.** Since task 26.6 the row "Affected images" named
`ghcr.io/mm-weber/dhc/grafana`. Read weeks later, with grafana 13.1.13 out, it
did not say that the issue was filed for 13.1.11.

**Now.** `ghcr.io/mm-weber/dhc/grafana:13.1.11-alpine3.23`: each affected
repository once for each full release tag, from the day's enumeration. valkey
and its compat variant, published under one name, are two entries.

**What does not change.** The title, the labels, which findings get an issue,
and how a close is graded. Issues already filed keep their text.

**When the enumeration cannot be read,** or lacks a scanned image, the step is
red and files no issue that day (the owner's choice of 2026-12-27). An issue
without its release would look complete. The next rescan files the finding.

**Measured.** With a tag of 18 characters 928 entries fit whole for a repository
name of 43 characters and 913 for one of 44; 1,000 give `73 of 1000`. The
catalogue has seven definitions.

**Tried on the published tags of 2026-12-27,** with a made-up finding in every
supported image of grafana and valkey. 53 rows, six platform manifests, one
row: `ghcr.io/mm-weber/dhc/grafana:13.1.11-alpine3.23,
ghcr.io/mm-weber/dhc/valkey:9.2.2-alpine3.23,
ghcr.io/mm-weber/dhc/valkey:9.2.2-alpine3.23-compat`. With valkey's rows taken
out of the enumeration the command ended by name and printed no issue.

**Not seen live.** The next cve issue a scheduled rescan files shows the row
(task 30.4).

## 2026-12-28: the secrets and environments a copy has to set are declared and held to the workflows (task 32.2)

*Images: none (the catalogue's own configuration). Req 7.7, 7.10, 7.12. Step 7
of RFC 0003's proposal, its first build part. Seen live on drill #620.*

**Before.** The secrets and environments GitHub keeps for this repository stood
in the manual's table alone. A workflow could read a new secret and nothing
said that the table was behind: on a scratch copy `renovate.yml` read
`DRILL_NEW` and `scripts/lint-workflow-policy.sh` ended with 0.

**Now.** `catalogue-policy.yaml` lists them, five lines:

| Workflow | Line |
| --- | --- |
| `build.yml` | `secrets: [DHI_USERNAME, DHI_TOKEN]` |
| `renovate.yml` | `secrets: [DHI_USERNAME, DHI_TOKEN, RENOVATE_TOKEN]` |
| `rescan.yml`, job `page` | `environment: github-pages` |
| `rescan.yml`, job `status-data` | `environment: status-data` |
| `rescan.yml`, job `status-data` | `secrets: [STATUS_DATA_DEPLOY_KEY]` |

The lint holds the workflows to the lists in both directions and names each
difference by workflow, job and name. `GITHUB_TOKEN` is never asked for.

**Five lines, not six.** The spec gave `rescan.yml` a secret of the repository.
Its `secrets.RENOVATE_TOKEN` stands in a comment, a fallback that was never
wired; no job of that file reads one. Found by reading each job's parsed YAML
and not the file's text.

**A job in an environment lists its secrets at its own entry.** That is
stricter than GitHub, where such a job can read the repository's secrets too.
The file then says for each secret where a copy sets it. The price: a copy
whose environment job needs a secret of the repository stores it in the
environment as well. No job here does.

**Ways past the rule, found while building and closed.** Each passed the lint
as first built, and each was seen failing first as a case of its own:

- `secrets['NAME']`, `SECRETS.NAME` and a name in an `if:` line were not seen
  (case 49).
- A read in a top-level `env:` block was not seen (case 50).
- `toJSON(secrets)`, a computed index and `secrets: inherit` take secrets that
  no list can hold. They fail whatever is declared (case 51).
- `${{ format('{{0}} is {0}', secrets.NAME) }}` hid its read: the lint ended
  the expression at the `}}` inside the text. GitHub's runner ends one at the
  first `}}` outside a quoted text (`actions/runner`, `TemplateReader.cs`), and
  so does the lint now (case 52).
- An environment given by an expression passed where the declaration repeated
  the expression letter for letter; a key without a value and a map without a
  name were silent. All three fail whatever is declared (case 53).

**Seen live** on #620, a drill pull request closed without a merge. Commit
1de63d9a added `DRILL_NEW: ${{ secrets.DRILL_NEW }}` to `renovate.yml`.
Validate run 52308919680 was red at the one step "workflow settings vs policy
file (Req 7.10)", 137 of 138 steps green, with the line `renovate.yml: job
'renovate' names secret 'DRILL_NEW', which is not declared under
workflows.renovate.yml.secrets (declared secrets: 'DHI_USERNAME', 'DHI_TOKEN',
'RENOVATE_TOKEN')`. Commit 877a7e91 took the line out; run 52311688134 was
green, 138 of 138.

**Not seen live.** A refusal for an environment: a job with a made-up
environment that runs would create it on GitHub, so that stays in the suite
(`scripts/lint-workflow-policy_test.sh` cases 44, 45 and 53). The other
refusals are held by cases 42 to 54, 100 cases in all, 0 failures.

**Not checked by this.** Whether GitHub holds a listed secret or environment:
the lint compares the workflows with the file. Asking GitHub is the preflight
command (task 32.3).

**Limits.** An environment's name is compared as written, though GitHub
compares it without regard to case. A text between single quotes inside an
expression is not read, as GitHub reads it as a text.

## 2026-12-29: validation passes on a catalogue of one image (task 33.2)

*Images: none (the catalogue's own tests). Req 7.24. The owner's decision of
2026-12-28: a new catalogue starts with the small Go service switched on alone.*

**Before.** Measured on copies of main 0eaa8993. The 27 repository checks
passed on a one-image tree. Six places did not:

| Place | Others switched off | Others removed |
| --- | --- | --- |
| `lint-policy-schema_test.sh` | 5 failures | 5 failures |
| `lint-probes_test.sh` | 1 | 1 |
| `test/renovate/managers.test.mjs` | 4 | ended on a missing file |
| `lint-pins_test.sh` | passed | 22 |
| `TestProbeDeclarations` | passed | 3 probes named |
| the chart list in `validate.yml` | passed | failed |

**Now.** All six pass on both copies and on the full tree. A case about a rule
brings its own example. A case about a shipped image runs where that image is
and prints a line where it is not, for example `skip tarball pin: the shipped
grafana definition passes: image/grafana is not in this tree`.

**Counts on the full tree, before and after.** `lint-pins` 526 and 527, the
Renovate test 684 and 687, `lint-policy-schema` 103 and 103, `lint-probes` 14
and 14. With the others removed, `lint-pins` prints 3 skip lines and the
Renovate test 31.

**A probe no chart declares is allowed** (the owner's merge of #623). The Go
test logs it, and validate does not show the line: Go hides what a passing test
logs. A chart that names a probe the code does not have still fails.

**No longer noticed by two tests.** The probe suite asked for seven active
definitions and the Renovate test for no ignored path, so both failed when an
image was switched off here. Three checks still refuse one that drops out by
accident. Tried on a copy with only grafana's `active_set` line removed:
`lint-products.sh`, `lint-smoke.sh` and `render-tracking.sh --check` failed.
A deactivation that takes its records along passes, as the manual describes.

**How it was run.** In the devcontainer, on each of the three trees: 94 shell
suites, 26 checks validate calls in one line, both Go modules, the Renovate
test and the chart schema, 0 failures. Not run there: `provenance-real_test.sh`,
which cannot start in it.

**Not yet held.** Nothing stops a new line that names an example. The job that
runs both copies on every pull request is task 33.3.

## 2026-12-29: the parts that need no App, run on real inputs before their first use (tasks 34.2 to 34.12)

*Images: none (the catalogue's own tooling). Req 3.17 to 3.22, 7.29, 7.32 to
7.34. Built and tested here, not yet run on main.*

**The pin check.** On the real `test/go.mod` of #508 and #519 it failed with two
errors: `e2e.yml` and `validate.yml` had go-version 1.26.0, not 1.26.7.
`scripts/sync-go-version.sh test` changed those two lines, and the pin check
passed. The script also ran inside `ghcr.io/renovatebot/renovate:42.68.5`.

**The checksum command,** real runs of `scripts/check-pin.sh`:

| Tool | sha256 | Published checksum | Signature |
| --- | --- | --- | --- |
| helm 4.3.3 | `6cdf79e68da335e67f615c89c9ff090ff4733dbfef5ee8fd5f93ffbdd7460656` | agrees | holds, George Jenkins, key BF888333D96A1C18E2682AAED79D67C9EC016739 |
| syft 1.58.0 | `8bf6b1b9f1cd0b9eaca595f8f4b45f5d2815850a5b0f78d31fac0023772d24e8` | agrees | holds |
| grype 0.124.0 | `eac3d7bfde660dcf286c32da3e470e1dd957fe5fe31bf4b32967587b35fb28fe` | agrees | holds |
| cosign 2.6.6 | `5fa3aa8eb78b8bdb29f129ee080a7581b411fa2240e270174f8b0ce18ef78905` | agrees | not checked, Sigstore's service out of reach |

The cosign run ended with exit 2 and printed no line to record. All eleven
tools at their pinned versions gave the recorded sha256.

**Drills,** syft 1.58.0 from a local server:

- One byte changed: exit 1, sha256
  `e5ad165f114bfd24b72040519bb54fa32ba8de5ebd826ca7ad64025a82a0d893` against the
  published `8bf6b1b9...`, no line to record.
- The checksums file changed to match: exit 1, cosign refuses the signature.
- The checksums file missing: exit 2, "published checksum: not read: ... HTTP
  404, after 4 attempts", no line to record.

**The bypass check.** `scripts/check-no-bypass.sh` with the owner's token
answered "always" for `main_sec`, exit 1, as expected before the App exists.

**The change record.** `scripts/pr-change.sh` read #566's real change.

**Not seen live.** No Renovate run has used any of this, and no review was
written on GitHub.

## 2026-12-29: both one-image copies are checked on every pull request (task 33.3)

*Images: none (the catalogue's own tests). Req 7.24 to 7.26 and 7.11. Follows the
entry on task 33.2 of the same day, whose last lines said that nothing held the
repair yet.*

**What runs.** Validate's job `one image` writes two copies of the tree that
keep the first definition of `active_set`, the others switched off or removed,
and runs on each the steps of validation's other jobs. `one image gate` is the
required check over both.

**Green first.** #634 on c55cc8b5, validate run 52609504200: both copies green,
15 minutes with the others switched off, 17 with them removed. The longest job
until then, `yamllint, pin lint, policy tests`, took 12 minutes in the same run
and 15 on #632, so a pull request waits a few minutes longer.

**Red on the drill.** #635, never merged, adds a case to
`scripts/lint-accounts_test.sh` that copies `image/grafana`. Validate run
52609630676: this tree green, the copy with the others switched off green, the
copy with them removed red with one named failure, and the gate red:

```text
one-image-checks: one image, the others removed: step 'runtime account lint unit
tests (Req 1.4)' failed with exit 1: scripts/lint-accounts_test.sh (Req 7.26)
```

**A seventh place.** The entry on task 33.2 counted six. With the examples
removed, the manual's link to `chart/valkey/README.md` led nowhere and the link
check failed; that check had not been run on the copies. The manual now names
the file without a link.

**What the job refuses.** `scripts/one-image-checks.sh` runs a step only where
it knows how GitHub would. A key, a condition or an expression it does not know
stops the job before any step runs, for example `timeout-minutes`.

**Until the owner adds the check to the live ruleset** (register row M28), a red
copy does not block a merge, and the daily rescan reports the difference.
Done the same day at 22:50 UTC, after the merge of #634 (9850bfd6): the live
ruleset was read afterwards and equals the committed file.

## 2026-12-29: grafana 13.1.13, one plugin left behind, five findings transferred, the openfga exception retired

**The owner's call of 2026-12-29:** 13.1.13 (Renovate's #397) with a transfer
for the bundled zipkin plugin until 2027-02-26, the server's fixes taken now.

**Measured on 2026-12-29, on both release tarballs of 13.1.13.** Their sha256
are the two values the definition pins, `42861230e223…` (amd64) and
`fa7d35bde2c9…` (arm64). Read with `go version -m`, the same on both:

| Binary | Go | `golang.org/x/net` | The five findings |
|---|---|---|---|
| `bin/grafana` | go1.26.12 | v0.65.0 | none reported |
| `data/plugins-bundled/elasticsearch/gpx_…` | go1.27.5 | v0.64.0 | none reported |
| `data/plugins-bundled/zipkin/gpx_…` | go1.27.3 | v0.62.0 | all five |

Trivy 0.77.0 (the pin), database of 2026-12-29, severity HIGH and CRITICAL, on
the extracted binaries of both platforms: six rows on the zipkin plugin
(CVE-2026-97044 on two packages), the two tempo rows on `bin/grafana`, nothing
else. With this entry's exceptions only the two tempo rows stay, which the
`fixed` statements below cover.

The findings are CVE-2026-97044 (#546), CVE-2026-97048 (#548), CVE-2026-97049
(#549), CVE-2026-97050 (#554) and CVE-2026-97053 (#550). The build of #397
names the versions go1.27.3 and v0.62.0 for each of them, which only the zipkin
plugin carries, and its function notice on the amd64 plugin reads "listed
functions present" for all five, so not_affected is forbidden (Req 6.14).

**Where the fix is.** grafana/grafana-zipkin-datasource#156 moved the plugin's
main to go 1.27.5 on 2026-12-24. Its newest release is v12.4.13 of 2026-11-10,
so no Grafana release can bundle the fix yet. #94 there, the tracker of the
earlier rounds, was closed on 2026-11-27; the entries name
grafana/grafana#131863, open, on bundled plugins built with an older Go.

**The decision.** Five entries in `triage/accepted-risk/grafana.yaml` on
`plugins-bundled/zipkin/*` alone, treatment `transfer`, decided 2026-12-29,
`expired_at` 2027-02-26. They are published as `affected` (Req 6.8). Exit: a
13.1.x release that bundles a zipkin build on Go 1.27.5 or later. The other
choice, leaving the plugin out, is declined as on 2026-10-13: the image would
no longer replace Grafana's own.

**The openfga exception, retired as fixed.** CVE-2026-137181 (#460) waited on
openfga v1.23.0 in a 13.1.x release. `bin/grafana` of 13.1.13 carries v1.23.0.

**The two tempo statements, carried.** `bin/grafana` of 13.1.13 carries
`github.com/grafana/tempo` at `v1.5.1-0.20260427112133-525d1bab07e0`, with no
replacement, the commit 13.1.11 pinned. GitHub's compare, asked again on
2026-12-29, puts it 337 commits ahead of CVE-2026-21728's fix (650eb198) and
218 ahead of CVE-2026-28377's (bb8ca663), 0 behind either. Each of
`vex/CVE-2026-21728.openvex.json` and `vex/CVE-2026-28377.openvex.json` gains
one `fixed` claim at `13.1.13-alpine3.23`; the earlier claims stay (Req 6.22).

**Not measured.** The zipkin plugin's functions on arm64: its versions and its
scan are read, a function notice is not. Whether an attacker reaches the code in the plugin.

## 2026-12-30: a test holds that Renovate writes no checksum (task 34.4)

*Images: none (the catalogue's own tests). Req 7.35 and 7.11. #639.*

**What runs.** One block of `test/renovate/managers.test.mjs` asks the pinned
Renovate 42.68.5 what each manager of `renovate.json5` would rewrite for the 11
pinned tools and the 4 Python packages, which built-in managers are on, and
which tasks run on those branches.

**Seen failing.** `renovate.json5` broken in a scratch copy, one change at a
time; the unbroken copy green:

- The tool pattern reading on into `_SHA256=`: red, 11 tools named.
- The Python pattern reading on into `--hash`: red, 4 packages named.
- `pip_requirements` switched on: red, named.
- Grafana's task keyed on the datasource, as on 2026-09-02: red, each tool named.

The first three turned no other check red, so nothing held the rule before.

**Live.** #501 (cdf7c54b) changes one line, cosign 2.6.5 to 2.6.6, and #563
(880332fa) changes pyyaml 6.0.4 to 6.0.5 and no hash.

## 2026-12-29: one command reads what GitHub holds for a copy and names what is missing (task 32.3)

*Images: none (the catalogue's own configuration). Req 7.21, 7.22, 7.23. Step 7
of RFC 0003's proposal, its second build part. Run against this repository and
from a scratch root; nothing was changed on GitHub.*

**Before.** What a copy needs outside its files stood in the manual's table,
in four register rows and in prose, and nothing asked GitHub whether it was
there. On 2026-11-04, with the page switched off for the drill of task 16.13,
that setting showed 19 minutes into rescan run 41748083578, as `Failed to
create deployment (status: 404)` (LOG 2026-11-01).

**Now.** `scripts/preflight.sh <owner>/<repository> [root]` reads GitHub once
and changes nothing there. It prints one line for each declared secret, each
declared environment and its rules, the deploy keys, private vulnerability
reporting, each committed ruleset, public, issues, the page's source and
Dependabot alerts, then a closing line that counts them. A line is `ok`, or
`missing` with what GitHub holds instead and the address where a person sets
it, or `not read` with the reason.

| Result | Meaning |
| --- | --- |
| 0 | every line is `ok` |
| 1 | a line is `missing` |
| 2 | nothing is missing and a line is `not read` |
| 3 | no verdict: the command could not start, or stopped on an error of its own |

The manual's "Operator setup" is now one numbered list of the fifteen things a
person sets, and its item 16 is the command.

**Seen live, this repository.** At 2026-12-29T19:10:14Z on commit de37a21b, with the
devcontainer's token, which holds `pages=read` and none of `secrets=read`,
`environments=read` and `administration=read`. Result 2, standard error
empty, every line:

```text
not read  secret DHI_USERNAME (build.yml, renovate.yml): GitHub answered 403 and asks for the permission secrets=read
not read  secret DHI_TOKEN (build.yml, renovate.yml): GitHub answered 403 and asks for the permission secrets=read
not read  secret RENOVATE_TOKEN (renovate.yml): GitHub answered 403 and asks for the permission secrets=read
ok        environment github-pages (rescan.yml job page): GitHub holds it
ok        rules of environment github-pages (register rows M23 and M36): it serves main alone, without reviewers or a wait timer
ok        environment status-data (rescan.yml job status-data): GitHub holds it
ok        rules of environment status-data (register rows M23 and M36): it serves main alone, without reviewers or a wait timer
not read  secret STATUS_DATA_DEPLOY_KEY of environment status-data (rescan.yml job status-data): GitHub answered 403 and asks for the permission environments=read
not read  deploy keys (ruleset status-data-writer; Req 6.71, register row M36): GitHub answered 403 and asks for the permission administration=read
ok        private vulnerability reporting (Req 9.2, register row M15): it is on
ok        ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds it as committed
ok        ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): GitHub holds it as committed
ok        ruleset status-data (.github/rulesets/status-data.json; Req 9.8, register row M15): GitHub holds it as committed
ok        public (release.public: true; Req 2.21): the repository is public
ok        issues (Req 6.3: the rescan files each finding as an issue): they are on
ok        the page's source (release.page: true; Req 6.61, register row M23): GitHub Actions
not read  Dependabot alerts (Req 3.14): GitHub answered 403 and asks for the permission administration=read
preflight: 11 ok, 0 missing, 6 not read
```

GitHub refused four reads with 403, and the six lines they serve are
`not read`, each with the permission GitHub's answer names. None is counted as
held.

**Seen live, a missing thing.** At 2026-12-29T19:10:21Z on the same commit, with a scratch
copy of the policy file as the root, in which one more job of `rescan.yml`,
`drill`, names an environment `drill-absent` with the secret
`DRILL_ABSENT_SECRET`. Nothing was pushed, so GitHub created nothing. Result
1, standard error empty, every line:

```text
not read  secret DHI_USERNAME (build.yml, renovate.yml): GitHub answered 403 and asks for the permission secrets=read
not read  secret DHI_TOKEN (build.yml, renovate.yml): GitHub answered 403 and asks for the permission secrets=read
not read  secret RENOVATE_TOKEN (renovate.yml): GitHub answered 403 and asks for the permission secrets=read
ok        environment github-pages (rescan.yml job page): GitHub holds it
ok        rules of environment github-pages (register rows M23 and M36): it serves main alone, without reviewers or a wait timer
missing   environment drill-absent (rescan.yml job drill): GitHub holds no environment of this name; create it at https://github.com/mm-weber/dhc-pipeline/settings/environments
missing   rules of environment drill-absent (register rows M23 and M36): GitHub holds no environment of this name; create it at https://github.com/mm-weber/dhc-pipeline/settings/environments
ok        environment status-data (rescan.yml job status-data): GitHub holds it
ok        rules of environment status-data (register rows M23 and M36): it serves main alone, without reviewers or a wait timer
missing   secret DRILL_ABSENT_SECRET of environment drill-absent (rescan.yml job drill): GitHub holds no environment of this name; create it at https://github.com/mm-weber/dhc-pipeline/settings/environments
not read  secret STATUS_DATA_DEPLOY_KEY of environment status-data (rescan.yml job status-data): GitHub answered 403 and asks for the permission environments=read
not read  deploy keys (ruleset status-data-writer; Req 6.71, register row M36): GitHub answered 403 and asks for the permission administration=read
ok        private vulnerability reporting (Req 9.2, register row M15): it is on
ok        ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds it as committed
ok        ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): GitHub holds it as committed
ok        ruleset status-data (.github/rulesets/status-data.json; Req 9.8, register row M15): GitHub holds it as committed
ok        public (release.public: true; Req 2.21): the repository is public
ok        issues (Req 6.3: the rescan files each finding as an issue): they are on
ok        the page's source (release.page: true; Req 6.61, register row M23): GitHub Actions
not read  Dependabot alerts (Req 3.14): GitHub answered 403 and asks for the permission administration=read
preflight: 11 ok, 3 missing, 6 not read
```

**Found by a real run.** At 2026-12-29T18:57:36Z, on commit e2d12f9f, a run
for a name GitHub does not hold, `mm-weber/dhc-pipeline-no-such-name`, printed
`missing   Dependabot alerts (Req 3.14): they are off` with the address to
switch them on, for a repository that does not exist. GitHub answers 404 where
alerts are off and also where the token does not see the repository. Closed
test-first (case 62). The run repeated at 2026-12-29T19:10:26Z on commit de37a21b printed
`not read  Dependabot alerts (Req 3.14): GitHub answered 404 for a repository it does not show without a token: alerts are off, or the token does not see the repository`
and closed with `preflight: 0 ok, 1 missing, 16 not read`, result 1.

**Not seen live.** An `ok` for the names of the secrets, for the deploy keys
and for Dependabot alerts: the token here lacks the three permissions. Those
lines are held by the suite, `scripts/preflight_test.sh` (61 cases, 1448
assertions, a step of validate), with GitHub's answers on file under
`scripts/testdata/preflight/`. They wait for the successor's cut, where the
command meets a new repository.

**Not checked by this.** Whether a credential works: GitHub shows the names of
secrets, never their values. Whether the packages are public: there is none
before the first release, and the daily rescan checks it from then on
(Req 2.21).

**Limits.** Each is a row of the track's deviations log
(`conductor/tracks/preflight_20261226/plan.md`).

- The first 100 entries of each list are read.
- One rule holds for every declared environment: the default branch alone, no
  reviewer, no wait timer.
- A private repository gets `not read` on the lines read without a token, so
  the command is run once the repository is public.
- A name's letters outside ASCII are compared exactly; A to Z without regard
  to case.

**An incident while building.** On 2026-12-28 a throwaway copy of the command,
made by the agent that writes the tests, ran the real
`scripts/check-governance.sh` with an environment that held `PATH` alone. The
script took its default address and sent reads without a token for the made-up
repository `acme/cat` to api.github.com for about a minute. No token was sent
and nothing was changed. Since then a guarded stand-in takes the script's place
in every throwaway and runs nothing unless the address is this machine.

## 2026-12-30: the preflight command after its review, with a line for the bypass list of each ruleset (task 32.3)

*Images: none (the catalogue's own configuration). Req 7.21, 7.22, 7.23.
Follows the entry of 2026-12-29 on the same command, before its pull request
#633 was merged. Run against this repository and from three scratch roots;
nothing was changed on GitHub.*

**The review.** On 2026-12-29 the owner asked for a review of #633, and six
reviewers read its diff: code, silent failures, tests, comments, types,
simplification. Seven defects, each closed test-first:

| Slice | Before | Now |
| --- | --- | --- |
| 63, 64 | In a root named `copy[1]` the command found none of the three committed rulesets: 13 `ok` lines and result 0, no ruleset line among them | A path is taken as written, in the command and in `scripts/check-governance.sh` |
| 65 | A 404 on the alerts read stayed `missing ... they are off` where the read of the repository had failed in another way than a 404 | `missing` only where GitHub shows the repository to anyone; in every other state `not read` |
| 66 | An entry of an environment's branch list whose kind was neither branch nor tag counted as a branch: `ok`, result 0 | An answer of another shape, `not read` |
| 67 | A `glob.py`, `json.py` or `yaml.py` lying in the folder the command was called from ran inside it, with the token in its environment | Nothing is imported from that folder, and the two scripts the command runs start from `/` |
| 68 | A key of the policy file that YAML reads as a date ended the run in an error of the command's own | The line that names the file, the place and the value |
| 69 | A file that was there and could not be opened read "it is no JSON" or "no policy file at" | `cannot be read (Is a directory)`, the system's own reason |

**Behaviours no case held.** The review broke the command in eleven places on
a throwaway copy and every assertion still passed. Ten have a case now (slices
70 to 79), each passing against the command and failing against a copy with
that line broken. One of them speaks https to the stand-in, where every other
case speaks plain http: without the one line that reads an https answer as it
is, a redirect was followed with the token. The eleventh, the default address
`https://api.github.com`, gets no case: no test here sends a request there.
With a proxy set by whoever ran it, 737 of the suite's assertions failed; its
head drops the caller's proxy settings now (slice 80).

**The bypass list.** A ruleset's `ok` did not cover its bypass list, the list
of who may push past it. GitHub shows that list to no reader without a token,
and `scripts/check-governance.sh` reads without one. The daily rescan pushes
its status data past the ruleset `status-data-writer` with a deploy key, so a
copy whose ruleset lacks that entry read `ok`. With the owner's yes of
2026-12-30 each committed ruleset has a second line. The command reads the
ruleset once more, with the token, by the id the governance script's record
names, and holds the list against the committed file's. Criterion 7.21 names
it; slices 81 to 84.

**The run against this repository**, 2026-12-30T11:14:02Z on commit ca743149,
with the devcontainer's token; result 2:

```text
not read  secret DHI_USERNAME (build.yml, renovate.yml): GitHub answered 403 and asks for the permission secrets=read
not read  secret DHI_TOKEN (build.yml, renovate.yml): GitHub answered 403 and asks for the permission secrets=read
not read  secret RENOVATE_TOKEN (renovate.yml): GitHub answered 403 and asks for the permission secrets=read
ok        environment github-pages (rescan.yml job page): GitHub holds it
ok        rules of environment github-pages (register rows M23 and M36): it serves main alone, without reviewers or a wait timer
ok        environment status-data (rescan.yml job status-data): GitHub holds it
ok        rules of environment status-data (register rows M23 and M36): it serves main alone, without reviewers or a wait timer
not read  secret STATUS_DATA_DEPLOY_KEY of environment status-data (rescan.yml job status-data): GitHub answered 403 and asks for the permission environments=read
not read  deploy keys (ruleset status-data-writer; Req 6.71, register row M36): GitHub answered 403 and asks for the permission administration=read
ok        private vulnerability reporting (Req 9.2, register row M15): it is on
ok        ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds it as committed
ok        bypass list of ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds it as committed
ok        ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): GitHub holds it as committed
ok        bypass list of ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): GitHub holds it as committed
ok        ruleset status-data (.github/rulesets/status-data.json; Req 9.8, register row M15): GitHub holds it as committed
ok        bypass list of ruleset status-data (.github/rulesets/status-data.json; Req 9.8, register row M15): GitHub holds it as committed
ok        public (release.public: true; Req 2.21): the repository is public
ok        issues (Req 6.3: the rescan files each finding as an issue): they are on
ok        the page's source (release.page: true; Req 6.61, register row M23): GitHub Actions
not read  Dependabot alerts (Req 3.14): GitHub answered 403 and asks for the permission administration=read
preflight: 14 ok, 0 missing, 6 not read
```

**A bypass list that differs**, at 11:14:16Z on the same commit, from a scratch
root whose copy of `status-data.json` lets a deploy key through where GitHub's
ruleset lets nobody. Result 1; the three lines that differ from the run above:

```text
not read  deploy keys (ruleset status-data-writer, status-data; Req 6.71, register row M36): GitHub answered 403 and asks for the permission administration=read
missing   bypass list of ruleset status-data (.github/rulesets/status-data.json; Req 9.8, register row M15): committed DeployKey (always), live none; edit it at https://github.com/mm-weber/dhc-pipeline/settings/rules
preflight: 13 ok, 1 missing, 6 not read
```

A copy whose ruleset lets no deploy key through gets this line for
`status-data-writer`: the committed file names the deploy key, GitHub's
ruleset nobody.

**The other runs repeated** on that commit. The scratch root that declares
`drill-absent`, at 11:14:10Z: the three `missing` lines of 2026-12-29 and
`preflight: 14 ok, 3 missing, 6 not read`, result 1. The name GitHub does not
hold, `mm-weber/dhc-pipeline-no-such-name`, at 11:14:22Z:
`preflight: 0 ok, 1 missing, 19 not read`, result 1, with the alerts line

```text
not read  Dependabot alerts (Req 3.14): GitHub answered 404 for a repository it does not show without a token: alerts are off, or the token does not see the repository
```

**Not seen live.** As on 2026-12-29, an `ok` for the names of the secrets, the
deploy keys and Dependabot alerts: the token here lacks the three permissions.
For a bypass list: one GitHub withholds from a token, a refusal and an answer
of another shape. Cases 83 and 84 hold them with made-up answers. The suite
stands at 79 cases and 2054 assertions.

**Limits, new or newly said.** Each is a row of the track's deviations log
(`conductor/tracks/preflight_20261226/plan.md`).

- A secret the repository gets from its organization is not read, so it reads
  `missing`.
- Where no ruleset file is committed and GitHub's list of rulesets cannot be
  read, no line says so.
- A committed ruleset file without `bypass_actors` is `not read` on its bypass
  line until the file names a list, `[]` for none.
- Which right a token needs for a bypass list is not measured. The token here
  reads it; a token GitHub does not show it to gets `not read` with no
  permission named.
- The reporting line rests on how `scripts/check-governance.sh` reads GitHub's
  answer: a text `"false"` would read as on there.

## 2026-12-30: Renovate runs as its own App, and an approved pull request of it is merged (task 34.13)

*Images: none (the catalogue's own automation). Req 3.16, 3.17 and 7.11. #640, #644.*

**The runs.** Each on `main` after the merge of #640, each green, each with the
line `check-no-bypass: the identity behind RENOVATE_TOKEN bypasses nothing on
main of mm-weber/dhc-pipeline (rulesets: main_sec)` before Renovate's step:

- 52808416066, 18:01 UTC, a dry run: the token, the bypass check, the alert read.
- 52810950573, 18:15 UTC, the first run that writes: the App opened a dashboard
  of its own, #642, and left the 17 older pull requests alone ("PR Edited
  (Blocked)", their commits have another author).
- 52823647384, 19:28 UTC: #450 had been closed and its branch deleted; the App
  opened #644 with the same one-line change (curl-multi 8.24.0).

**The commits.** `dhc-renovate[bot]` is the author, GitHub the committer, and
GitHub reports each as verified: d3e71801 and, after a rebase, 0985d582.

**The refusal.** Not seen in a workflow run, since the App bypasses nothing. By
hand with the owner's token on 2026-12-29 the same script answered "always" for
`main_sec`, exit 1.

**What held #644 back.** Approved, green and up to date, it stayed blocked:
"Code scanning is waiting for results from CodeQL". `main_sec` asks for CodeQL's
results, and CodeQL was not set up here, which merges by the administrator's
bypass had hidden. The owner switched on the default setup at 22:16 UTC (run
52851266001). Closing and reopening #644 started no scan; a new commit did (run
52858202401).

**An approval outlived a rebase.** The owner approved at 21:18 and 22:47 UTC.
Renovate rebased the branch at 23:02 (0985d582), the diff unchanged. Both
reviews still read APPROVED, now on 0985d582, although
`dismiss_stale_reviews_on_push` is on. The last required check ended at
23:22:04, the owner merged at 23:22:57. Whether the bypass box was ticked is not
readable with the token here.

**CodeQL's first two alerts** could not be read with that token either. CodeQL
2.27.7 run locally on 96d84dbe for the workflows, JavaScript and Python gives
two results, both `js/incomplete-url-substring-sanitization` in
`test/renovate/managers.test.mjs` (lines 151 and 179): string comparisons in a
test, no address is opened. Go was not run locally.

## 2026-12-31: each record says what a seed does with it, and a check holds it (task 35.2)

*Images: none (the catalogue's own list). Req 7.36, 7.37 and 7.11. #649; the
drill #650, never merged.*

**What changed.** Every entry of `records-and-fixtures.yaml` says its `kind`,
`record` or `fixture`. Each record says under `seed` what a seed, the tree a new
catalogue starts from, does with it: `keep`, `start-empty` or `leave-out`. 21
records (11 kept, 5 started empty, 5 left out) and 2 fixture kinds, which say no
word. `conductor/` is entered by its parts. Two kinds of file are new in the
list: the exception files under `triage/accepted-risk/` (left out) and the
hand-written Go advisories under `triage/go-advisories/` (kept).
`scripts/lint-seed-treatments.sh` holds the list in validation. No command
writes a seed yet (task 35.3).

**Seen failing.** Seven behaviours, each written as a failing case first
(`scripts/lint-seed-treatments_test.sh`, 82 checks):

- A record without a treatment: named by its path.
- A word that is none of the three: named by its path and that word.
- A fixture that carries a treatment: named by its path.
- An entry that says no kind, or one that is neither word: named by its path.
- An entry with no path: named by its place in the list.
- A run that judged nothing (no list, no YAML, no list under `leave`): exit 2.
- The passing line that counts the records by word.

On main's list as it stood (278beedc) the check failed with 13 lines, one for
each entry. Six cases were written after their behaviour was built; each turned
red against a scratch copy of the script broken in the one line it rests on.

**The rename command reads the list as before.** Two scratch copies of the tree
were renamed to the made-up names `globex/images` and
`ghcr.io/globex/hardened`, one with the former list and one with this one: 66
files written each time, and the two results differ in the list alone. The list
named 723 tracked files and names 725. The two more are the exception file and
the Go advisory, and neither holds a name the rename writes.

**Live.** On #649 (0beb6fac, validate run 52971185681) the step "each record's
treatment in a seed is declared" was green. The drill #650 has two commits:

- 234c141b takes `seed: leave-out` from `triage/vex/`. Validate run 52971249271:
  the job `yamllint, pin lint, policy tests` red at that one step, with
  "triage/vex/: a record of past events with no treatment in a seed: seed is
  one of keep, start-empty, leave-out (Req 7.37)".
- fb4671cd gives `docs/archive/` the word `reset`. Validate run 52971367437: the
  same step red with that line and "docs/archive/: seed 'reset' is none of
  keep, start-empty, leave-out (Req 7.37)". Both one-image jobs red too, each
  naming the step, since each copy holds the same list, and `one image gate`
  red.

## 2027-01-01: one command writes a seed of this tree, and refuses what would make it guess (task 35.3)

*Images: none (the catalogue's own tree). Req 7.38, 7.39 and 7.40, and 7.11.
#657.*

**What changed.** `scripts/seed-catalogue.sh <new directory>
<owner>/<repository> <registry namespace> [root]` writes a seed, the tree a new
catalogue starts from, into a directory that is not there yet. It builds on
three commands of this tree: `lint-seed-treatments.sh` judges the list,
`one-image-copy.sh off` makes the copy, `rename-catalogue.sh` writes the two
new names. Between them it treats each record as `records-and-fixtures.yaml`
says, empties the removed list, sets `release.provenance` to `required` and
renders the policy and the recipe to it. The seed is one commit with none of
this repository's history. Two things are not built: the seed's own
`README.md` and `SECURITY.md` (task 35.4; the seed holds this repository's, and
the command's last line says so), and a job that writes a seed on every pull
request (task 35.5).

**Run on this tree.** On 2027-01-01 in the devcontainer, on branch
`seed-command` at 7ab3f6a4, under the made-up names `globex/images` and
`ghcr.io/globex/hardened`: exit 0 after 3.6 seconds, standard error empty. The
rename's four lines (397 files left as written, 24 addresses of past events, 5
lines of `CODEOWNERS` that ask the former owner, 66 files written), then:

    seed-catalogue: wrote <new directory>, a seed of 'mm-weber/dhc-pipeline' at commit 7ab3f6a4 as 'globex/images' under 'ghcr.io/globex/hardened': one active definition, hardened-app, 6 other(s) switched off; of 21 record(s) of past events 11 kept as written, 5 started empty, 5 left out (334 file(s)); 8 link(s) to what was left out now lead to the source; README.md and SECURITY.md are still the source's own (Req 7.38)

Counted in that seed:

- 689 tracked files in one commit on `main`, by `seed-catalogue`, unsigned.
  `git status` is empty there, and in the root as before the run.
- No statement under `triage/vex/`, no exception file, no track folder, no file
  under `tasks/` or `docs/archive/`.
- `revocations: []` and `removed: []`, and `release.provenance: required`.
- 231 ledger rows, each `unexercised`.
- One dated log entry, `2027-01-01: this catalogue starts as a seed of
  mm-weber/dhc-pipeline`, with the commit in full.
- One commented example below the removed list and in each of the two track
  registries, two below the revocation record, each marked as made up.

**Every step of validation on that seed.** `scripts/one-image-checks.sh` in
the devcontainer: 158 steps ran and 12 were left out, as the command leaves them
out for any copy. 146 passed and 12 failed, each for a reason of the
devcontainer that says nothing of the seed:

- The yamllint step stops at its `pip install --require-hashes`: the Python
  here is externally managed. `yamllint` run by hand on the seed's tracked
  YAML files: exit 0.
- `renovate validator signatures`: sigstore's TUF mirror cannot be reached
  from here.
- 10 Go steps: Go's checksum host, `sum.golang.org`, was out of reach, so the
  Go 1.27.5 toolchain the two modules ask for could not be verified. The same
  step fails on this tree itself. Run by hand on the seed through a local
  relay to that host, all ten pass: the toolchain check, `go mod tidy -diff`,
  `go vet`, `go build` and `go test` in `test/`; the first three and
  `go test` in `triage/rescan/`; and the advisory check (`all 17 functions
  found`). The seed's module path is `github.com/globex/images`.

The link check passes on the seed (lychee 0.24.2: 803 links, 675 checked, 128
excluded, 0 errors), and so does `scripts/render-verification.sh --check`.

**A seed of that seed.** The seed's own copy of the command, with the seed as
its root and the made-up names `initech/wares` and `ghcr.io/initech/sealed`:
exit 0 after 3.1 seconds. Its five entries to leave out name no file there (0
files left out). Each example stands once, the two track registries are the
first seed's byte for byte, and the log's one entry names `globex/images` and
the first seed's commit.

**Refused, nothing written.** Four runs, each exit 2 with nothing at the new
directory:

- The first call a second time: `'<new directory>' is already there, and a
  seed is written to a new directory only`.
- On a scratch clone of this tree, never pushed, with `seed: leave-out` taken
  from `triage/vex/` and committed there: the lint's own line naming
  `triage/vex/`, then `scripts/lint-seed-treatments.sh does not pass on
  '<root>', so what a seed does with each record is not declared`.
- On that clone with the list sound and one file git does not track,
  `notes.txt`: `'<root>' differs from its own commit in 'notes.txt', which git
  status names first`.
- On that clone with `README.md` edited: the same line, naming `README.md`.

**Seen failing.** 25 behaviours, each written as one failing case first and
seen red before its code (`scripts/seed-catalogue_test.sh`, 25 cases):

- What a seed holds (cases 1 to 11): the copy under the two names; each record
  as the list declares; the log; the ledger; the revocation record; the removed
  list; a new namespace that lies under the former one; the provenance mode;
  the two track registries; links to what is left out; one commit.
- How a run ends (12, 13, 16, 17): a failed write leaves nothing behind; the
  lines it prints; the arguments; the default root.
- Refusals (14, 15, 18 to 23): a new directory already there, taken while the
  run works, or inside the root; a record without a treatment; a record to
  start empty with no empty form; one file under two treatments; a refusal of
  the copy or the rename; a root that differs from its commit.
- A tree whose list names more than it holds (24, 25): an entry that names no
  tracked file; a seed of a seed.

Three things the cases found in the code, not in the plan:

- The copy takes every file git does not ignore as it stands on disk. A root
  with an edited file or a stray untracked one gave a seed whose log said "at
  commit X" of other bytes. Such a root is now refused (case 23).
- With a new namespace under the former one (`ghcr.io/acme/dhc/next` from
  `ghcr.io/acme/dhc`) the rename wrote the example under `removed` a second
  time: `.../dhc/next/next/example-app`. The example is now written after the
  rename (case 7).
- A cleanup I had allowed after a failed move deleted what another had put at
  the new directory in the meantime. The command now deletes nothing there
  (case 15).

**One suite of this tree changed.** `scripts/lint-policy-schema_test.sh` took
its removed entry from the tree's own policy file, and a seed has none. It now
brings an entry of its own: 103 of 103 on this tree and on a tree with
`removed: []`.

**A control digest the new registry does not hold.** `verification.control`
in a seed still names a digest this catalogue published. Measured on
2026-12-31 with kyverno 1.18.2 and 1.20.0 and this tree's policy, one image
at a time:

- `ghcr.io/mm-weber/dhc/grafana@sha256:1111...` (64 ones, a digest the
  registry does not hold): `error`, `MANIFEST_UNKNOWN: manifest unknown`.
- `ghcr.io/mm-weber/dhc/no-such-image` (a repository it does not hold):
  `error`, `DENIED: requested access to the resource is denied`.

`scripts/verify-catalogue.sh` takes `fail` alone for a rejection and reports
any other verdict as `control <image>: <verdict> (<message>); not a
rejection`. So the daily admission proof of a new catalogue fails by name
until it has released an image and names a digest of its own. The manual says
so under what stays a person's.

**Decided while building, each open to overrule.**

- A root that differs from its commit is refused, stray untracked files
  included. The other choice, to say so in the seed's log and go on, leaves a
  seed that no commit describes.
- Three mistakes end in the words of the tool that found them, with nothing
  written, and are no refusal of this command: a day `DHC_TODAY` does not
  hold, a root that is no git repository, a new directory whose parent is not
  there.
- The one ledger row that reads `harms consumers:` (2.36) keeps its reason in
  a seed, where the spec says every row reads `awaiting:`. The reason holds in
  any catalogue.
- The 8 links to what is left out lead to this repository at the seed's
  commit: 3 in a kept record under `data/`, 5 in `README.md`, `docs/lanes.md`
  and `docs/user-manual.md`. So those three files name `mm-weber/dhc-pipeline`
  in a seed, beside the addresses of past events the rename leaves as written
  (24 on this tree).
- Ledger row 7.38 stays `unexercised` until task 35.4: the seed does not hold
  its own two texts yet.

**Not held by a case.** Known, and left for a later task unless one bites:

- The new directory on another filesystem than `TMPDIR`: the move is a copy
  there, and a run killed during it can leave part of a seed.
- The caller's git environment: `GIT_AUTHOR_NAME` and its kin win over the
  command's made-up author, and `core.autocrlf` changes line ends.
- Link shapes other than `[text](target)`: a title, angle brackets, a
  reference.
- The bare name `dhc-pipeline`, without its owner, stays in 23 files of the
  seed, 12 of them outside the list: the rename writes whole names only, as
  before this task.

**Live.** The command's suite ran first on a pull request in validate run
53147704511 on 8ab2c0c6 (#657): the step "seed command unit tests (Req 7.38,
7.39, 7.40)" was green, and no check of that commit failed. That suite counts
the examples and holds those of the revocation record and the removed list to
each list's own reader once the comment marks are taken away.

## 2027-01-01: every job that runs our scripts reads YAML with the pinned PyYAML (task 37.2)

**What was open.** A pull request was checked with the pinned PyYAML 6.0.4. The
release after it read the same policy file with the copy on GitHub's machine,
and no record said which version that was.

**What GitHub's machine brings.** Read in the drill below (chart run
53214036903, image `ubuntu26/20261220.41.1`): Python 3.14.4, PyYAML 6.0.3 from
`/usr/lib/python3/dist-packages`, jq 1.8.1, yq 4.55.1. So a release on that
image read its switches and its statements with 6.0.3, not with the pin.

**What changed.** `scripts/setup-tools.sh` installs the packages of
`.github/requirements-ci.txt` into a fresh Python environment, in the step
directly after the checkout of 15 jobs (Req 7.43). `scripts/lint-workflow-policy.sh`
fails a job without that step (Req 7.44).

**Old against new.** PyYAML 6.0.1 to 6.0.4 against 6.0.5, in the devcontainer
with Python 3.11.2: the release switches, the tag lists and the OpenVEX
documents of all seven definitions, and the content of the 87 YAML files PyYAML
reads. The other 11 of the 98 are no plain YAML to any of these versions. 6.0.5
is the pin since #677, merged on 2027-01-02, and the comparison was run again on
that day. 44 files, every byte the same. One word changed by hand was seen. The
scan reports used as input were made up: one invented finding for each image,
and grafana's five accepted risks.

**What it costs.** The step took 2 to 4 seconds in each of its 10 runs on #679
(9 jobs, one of them twice), and the script's own suite 19 seconds in validate.
Each of the 15 jobs now needs PyPI: where it is down, a release stops at this
step and publishes nothing.

**Decided while building, each open to overrule.**

- The packages go into an environment of their own, not beside the machine's.
  `pip` skips a package whose version the machine already has, so its checksum
  would never be checked.
- The place of the imported file decides, not its version: a foreign copy of
  the pinned version was never held to the checksum. Only PyYAML is checked that way.
- 15 jobs and not 14: #678 added the job `approve` of `renovate-approve.yml`
  while this was built, and the new check named it. Where its install fails, it
  judges nothing and an earlier approval is withdrawn (Req 3.19). No suite
  holds that guard; its text was run by hand for both outcomes.

**What the check does not see.** The scripts Renovate starts inside its bot's
container run with that container's programs. The arm64 job is not judged.

**Live.** #679 on e9553d0a: validate run 53213969670 green. Drill #680, never
merged, takes the step out of the job `gate` of `chart.yml`: validate run
53214036897 red, naming `chart.yml` and the job `gate` (Req 7.44), and both
one-image jobs red at the same step.
