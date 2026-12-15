# Track specification: Every image started once before it is published

## Overview

**Track ID:** smoke-proof_20261215
**Type:** feature
**Priority:** medium (no clock; no broken image is on record, the gap is that none would be seen)
**Created:** 2026-12-15
**Author:** the owner, drafted by the agent
**Spec source:** `.specs/dhc-catalogue-mvp/tasks.md` task 17.5; Req 5.11 to 5.14 added and 7.7 amended by this track's pull request; design Decision 14 amended; the owner's option B of 2026-12-15

### Description

What happened, on 2026-12-14. Renovate's pull request #432 raised valkey to 9.2.2 and was merged at 06:14 UTC. Build run 49225426072 built valkey and valkey-compat 9.2.2, scanned, signed and attested them, and tagged them by 06:50 UTC. No step of that run, or of any run since, started either image. The e2e starts an image only through a chart, and only the digest the chart pins: the valkey chart pins 9.1.3-compat and runs the `-compat` tag alone, though its `deploys:` names both definitions (`chart/valkey/chart.yaml:14-21`). So the plain valkey image has never been started by a test of this repository, at any version, and 9.2.2-compat will be started first by the chart-pin bump that follows the publication.

Nightly rebuilds publish with no pull request at all. When a definition's package set changed since its last release, the nightly build pushes, signs and tags the new build (Req 2.15 to 2.17). In the thirty nights to 2026-12-14 that happened ten times on six nights: valkey and valkey-compat on 2026-11-16, 11-25, 12-01 and 12-03, valkey-compat alone on 11-27, cert-manager-cainjector on 12-14 (run 49400139991). Each was a new set of packages, published without anyone starting it.

What a start shows. Measured on 2026-12-15 against the published images, each started once with no network, a read-only root filesystem and every capability dropped:

| Image | Started with | Printed | Exit |
| --- | --- | --- | --- |
| valkey 9.2.2, valkey-compat 9.2.2 | `--version` | `Valkey server v=9.2.2 sha=00000000:0 malloc=jemalloc-5.3.0 bits=64 build=…` | 0 |
| grafana 13.1.11 | entrypoint `grafana`, `--version` | `grafana version 13.1.11` | 0 |
| cert-manager-controller, -webhook, -cainjector 1.21.3 | no arguments | `"starting cert-manager controller" … version="v1.21.3"`, then the error that no cluster is configured | 1 |
| hardened-app 0.1.1 | no arguments | `hardened-app 0.1.1 listening on :8080`, and it keeps running | none, stopped |
| A made-up fault: valkey 9.2.2 with `libssl.so.3` removed | `--version` | `Error loading shared library libssl.so.3: No such file or directory (needed by /usr/local/bin/valkey-server)` | 127 |

Two things the table taught. `--version` is not a safe default: given to grafana's image it starts the whole server, because the image's entrypoint is `grafana server …` and the flag lands after it; and the cert-manager binaries have no version flag at all. So each image needs its own declared start. And a start under the restrictions a cluster applies already proves the binary, its libraries and its entrypoint fit together: the made-up fault is the kind a package missing from a definition's list causes, and one start names it.

The owner chose option B on 2026-12-15: every image is started once before it is published, those a chart deploys included (A, images without a chart only, and C, none, were the other options).

Who gains, and when: every consumer of a published tag, on the first day a build produces an image that does not start. On 2026-12-14 that would have been valkey 9.2.2 had it not started.

### The state on 2026-12-15

Measured at main 2d61c98.

- On a pull request the build makes one linux/amd64 image and loads it into the runner's Docker (`.github/workflows/build.yml:459-490`); the scan gate reads it from there. Nothing runs it.
- On main the build pushes by digest, enumerates the platform manifests (`build.yml:1128`), scans each (`:1158`), gates, attests, signs and tags last (`:1411`, Req 2.7). Nothing runs them. The release job registers binfmt for arm64 (`docker/setup-qemu-action`, `:232`), so the runner can start an arm64 manifest under emulation.
- A nightly rebuild whose package set equals the published one is discarded before the push (`build.yml:387-457`, Req 2.15); nothing of it is published.
- The e2e installs each affected chart against the digests it pins, all published (Req 5.2), and runs the chart's probe (5.5). That is the only start of an image in this repository.
- `proofs:` in `catalogue-policy.yaml` is `{}` since the drill definition's retirement (task 16.16): every active definition is chart-proved. Its kinds are `chart` and `none`; a kind `smoke` is refused as not implemented (`scripts/definition-lib.sh:241`).
- Decision 14 named `smoke` as the next proof kind, for images no chart deploys, and its first candidate the `tests:` block of the definition schema of Docker Hardened Images. That block (`.spec.json` of docker-hardened-images/catalog, read 2026-12-15) is a list of entries with `name`, `directory`, `commands`, `exit-code` (required), `timeout` and `output`, described as "The tests to run on the image." GitHub's code search for `exit-code` in that repository finds the schema and three `guides.md` files, so no public definition uses the block; how the frontend runs it is not documented. None of the seven images carries a shell (`/bin/sh` absent in each, checked 2026-12-15).

## Functional requirements (EARS)

Each requirement is one EARS statement that passes the repository's validator (`node .claude/skills/ears-notation/scripts/ears-validator.js`, run over the statements in its acceptance-criteria shape); the notes beneath it carry the detail the statement binds.

### FR-1: Started before it is published (Req 5.11)

WHEN a pull request builds an image of an active definition, or a release pushes one by digest, THE CI Pipeline SHALL start that image once on every platform that build produced, with no network, a read-only root filesystem and no capabilities, before any scan, signature or tag of that image.

Notes:

- On a pull request: the loaded linux/amd64 image, in a step right after the build and before the local registry push and the scan gate.
- On a release, the nightly's included: every platform manifest of the pushed digest, each by its own digest, in a step right after "enumerate platform manifests" and before the release-time scan; arm64 under the binfmt the job already registers. Pull requests stay linux/amd64 alone (`build.yml:479`, a choice of 2026-08-04), so arm64 is started first on main, before its tags.
- The image's own entrypoint, user and working directory, with the check's arguments; the entrypoint is replaced only where the check names one (grafana). `docker run --network none --read-only --cap-drop ALL --security-opt no-new-privileges`. No `--user`: the image's own user is what a consumer runs.
- The container runs detached; its output is read until the text appears, it exits, or the time runs out; then it is removed. So a server (hardened-app) is stopped as soon as it has said what it must.
- Each start that passes writes one `::notice` annotation naming the definition, the platform and the line it matched, because a run's annotations can be read through GitHub's API where its log cannot (the ledger's evidence, FR-6).

### FR-2: What a start must print (Req 5.12)

IF a start of an image does not print its definition's smoke text within 60 seconds THEN THE CI Pipeline SHALL fail that build naming that definition and that platform.

Notes:

- The smoke text with `${VERSION}` replaced by the definition's `vars.VERSION`, the version its full release tag carries. So the check also says the image runs the version its tags will claim.
- Standard output and standard error together (cert-manager logs to standard error). The exit code is not judged: the three cert-manager images exit 1 without a cluster, after printing their version; hardened-app does not exit.
- On the made-up fault the step fails with an error annotation naming valkey and linux/amd64 and shows the start's lines under it, each behind `| ` so none opens a workflow command: up to 20 whole, beyond that the first 10 and the last 10. Measured on 2026-12-15 with the real script, the faulty image printed 37 lines, the cause (`Error loading shared library libssl.so.3`) on the first; a view of the last 20 alone, the first draft, did not show it.
- On main the run stops before anything is scanned, signed or tagged; the pushed digest stays untagged, as after a failed release gate (Req 2.13), and the run is red.

### FR-3: Declared per definition, checked in validation (Req 5.13, 7.7)

IF an active definition has no smoke check in its catalogue policy file, a smoke check names a definition outside that file's active set, or a smoke check has no smoke text THEN THE CI Pipeline SHALL fail validation naming that entry.

Notes:

- A map `smoke:` in `catalogue-policy.yaml`, keyed by the definition's name as `products:` is, each entry `text` (required), `args` (a list, may be empty) and `entrypoint` (a list, only where the image's own must be replaced). Its shape in `catalogue-policy.schema.yaml`; its one reader in `scripts/definition-lib.sh`, used by the lint and the build alike; the lint, `scripts/lint-smoke.sh`, in validate.
- A definition leaving the active set takes its check along, commented out where it stands with the date and the pull request, as its product record does (the owner's answer of 2026-12-11).
- The seven checks, each the start measured above:

| Definition | `entrypoint` | `args` | `text` |
| --- | --- | --- | --- |
| valkey, valkey-compat | | `[--version]` | `v=${VERSION} ` |
| grafana | `[grafana]` | `[--version]` | `grafana version ${VERSION}` |
| cert-manager-controller, -webhook, -cainjector | | `[]` | `version="v${VERSION}"` |
| hardened-app | | `[]` | `hardened-app ${VERSION} listening on :8080` |

### FR-4: A changed check runs in its pull request (Req 5.14)

WHEN a pull request changes an active definition's smoke check THE CI Pipeline SHALL build that definition in that pull request.

Notes: the affected-definitions step builds a definition whose check differs between the base branch and the head, as it builds the image an accepted-risk file names (Req 6.9). Without it a wrong text waits for that image's next build, which may be the pull request of an urgent fix.

### FR-5: What stays (Req 5.8 to 5.10)

THE CI Pipeline SHALL keep its chart probes, its e2e and its proof declarations as they are on main.

Notes: `proofs:` keeps its two kinds, and a kind `smoke` there stays refused: the smoke check is not a kind of proof chosen instead of a chart, it is held by every active definition beside its proof. A definition declared `none` is still named on every run as one no chart proves in a cluster; its smoke check is then its only test. The e2e, its probes and the chart-pin bump do not change.

### FR-6: The evidence (Req 7.11)

THE Repository SHALL record in its ledger a start on a pull request, a start on every platform of a release, a start that fails and a missing check refused, each with its run.

Notes:

- A pull request: phase 1's own, which changes `build.yml`, so its build makes hardened-app (the canary, `build.yml:154-159`) and starts it.
- A release: the first release on main after phase 1 merges, a Renovate bump or a nightly publish, read through its annotations: one notice per platform manifest.
- A failing start and a refused check: a drill pull request, never merged, as #323 was for 5.8 and 5.10: one commit gives hardened-app's check a text it does not print, and the build fails naming hardened-app and linux/amd64; a second removes the check, and validate fails naming hardened-app.
- Ledger rows 5.11 to 5.14 are unexercised until then.

### FR-7: Named for a reader (Req 7.1, 9.21)

THE Repository SHALL describe the smoke check in `docs/user-manual.md`, in each build lane of `docs/lanes.md` and in `docs/CONVENTIONS.md`.

Notes: the manual says what a check is and how to write one; the onboarding walkthrough's first pull request gains its check; one troubleshooting row starts from what a reader sees, "the build fails at the step that starts the image". The pull request lane and the release lane each gain one step naming 5.11. CONVENTIONS gains one rule. Its lines naming the drill definition as the reference instance of a `none` entry, stale since 2026-11-08, are corrected in this track's first pull request.

## Scope

### In scope

- The start on a pull request and on a release (FR-1, FR-2), the declaration and its lint (FR-3), the affected-definitions rule (FR-4)
- The seven checks (FR-3), the documents (FR-7), the evidence (FR-6)

### Out of scope

- The `tests:` block of the DHI definition schema (open question 1, answered A)
- Tests beyond a start: a SET and GET for valkey, an HTTP health call for grafana. The chart probes do that in a cluster (Req 5.5); a richer start can be declared later through a check's arguments
- arm64 on pull requests (FR-1); the e2e, its probes, 5.8 to 5.10 (FR-5)
- Starting digests published before the merge: only new builds are started. The seven supported tags of today were started by hand on 2026-12-15 (the table above)

## Dependencies

| Dependency | Type | Status | Notes |
| --- | --- | --- | --- |
| The spec amendment: 5.11 to 5.14 added, 7.7 amended, Decision 14 amended | spec | in this pull request | With task 17.5, the ledger rows and the track |
| binfmt in the release job | code | on main | `build.yml:232`, registered for the arm64 build |
| The product records (21.6) | code | merged (#516) | The pattern the `smoke:` map follows: a map keyed by name, its schema, one reader, one lint |
| Held rows (task 24.2, #526) | code | merged 2026-12-15 (80b322e) | Independent; its closing ticks follow the first rescan on main after it, in this track's next pull request |

## Risks

| Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- |
| An arm64 start fails under emulation though the image is sound | not known: the build cross-compiles and runs little arm64 code under emulation (`build.yml`, the comment above `docker/setup-qemu-action`), so this start is the first time an image's arm64 code runs at length. The first draft of this row said the build runs its compilers under emulation; that was not checked, and it is not so | a release stops, red, the digest untagged | The failure names the platform; the first release after the merge is read (FR-6) |
| An upstream release prints its version differently | low | that bump's pull request red at the start | The pull request changes the check with the bump, and FR-4 runs it |
| A future image writes to its root filesystem as it starts | low | its first pull request red | The start's last lines name the path; a writable directory is added to the check then, not before |
| A start is slow on emulation | low | seconds per platform | 60 seconds is the limit; grafana's start printed its version in under a second on amd64 |

## Open questions (the owner's calls)

Each is put in the pull request that carries this spec, with its options and costs, drafted to its recommendation.

- [x] 1. What starts the image: this repository's own step, `docker run` with the check declared in `catalogue-policy.yaml` (A), or the DHI `tests:` block in each `image.yaml`, tried first in a throwaway pull request to see whether the frontend runs it (B). Drafted: A. No public DHI definition uses the block, so how it runs (in which shell, on which platform, under which restrictions) is not documented; its `commands` are strings and none of the seven images has a shell; and finding out costs a throwaway pull request through `dhi.io`. If the frontend does not run it, A follows anyway. What B would win: the start inside the frontend, run by any build of the definition, here or elsewhere. The owner's answer, 2026-12-15: A.

## References

- `.specs/dhc-catalogue-mvp/requirements.md` Req 2.7, 2.13, 2.15 to 2.17, 5.2, 5.5, 5.8 to 5.14, 6.9, 7.7, 7.11; `.specs/dhc-catalogue-mvp/design.md` Decision 14 and the onboarding flow; `.specs/dhc-catalogue-mvp/tasks.md` task 17.5
- `.github/workflows/build.yml` (the jobs `changes` and `release`), `catalogue-policy.yaml` (`proofs`, `products`), `scripts/definition-lib.sh`, `scripts/lint-products.sh` and `scripts/lint-release-steps.sh`
- Build runs 49225426072 (valkey 9.2.2) and 49400139991 (the nightly that published cert-manager-cainjector); `data/image-onboarding-practices-2026-10-15.md` (the `tests:` block)
