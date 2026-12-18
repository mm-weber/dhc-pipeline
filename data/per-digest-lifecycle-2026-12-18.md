# FR-1 measurement: what the lifecycle's hold held back, 2026-09-09 to 2026-12-18

Track `per-digest-lifecycle_20261218`, FR-1. Measured 2026-12-18 (UTC 13:00 to 14:00) from the
devcontainer, read only: GitHub's REST API (the rescan's workflow runs, the jobs of every attempt,
each job's check-run annotations, the repository's issue events, the comments of #460) and one
read of an image index from ghcr.io. Nothing was dispatched, re-run or written. The readings are
kept beside this note in `data/per-digest-lifecycle-2026-12-18/` with a `SHA256SUMS`.

## What the hold is

The step "issue lifecycle, applied (Req 6.52, 6.53, 6.56, 6.57)" of `rescan.yml` applies the day's
closes, reopens and relabels after re-attestation (review D2, #189, merged 2026-09-09T13:43:51Z as
49da1e1). When the re-attestation record (`rescan-out/reattest.jsonl`) holds any line with
`failed`, it applies none of them, writes one error naming the count and the failed digests, and
fails the run. `scripts/reattest.sh` writes `failed` with one of six kinds:

| Kind | Leaves a scan report unattested |
| --- | --- |
| `definition unreadable` | yes: nothing is attested for the digest |
| `scan report attestation` | yes: the first manifest whose `cosign attest --type vuln --replace` fails, and the rest of that digest |
| `previous document unreadable` | no: the scan reports were attested; the OpenVEX document was not re-attested |
| `previous documents merge` | no, as above |
| `compile` | no, as above |
| `openvex attestation` | no, as above |

The record covers every tag-referenced digest. The lifecycle tool reads only the supported digests
(`LoadSupported`, column 6 of the enumeration `supported`).

## The runs

`rescan-runs.tsv`: every run of `rescan.yml` created after #189's merge and completed by
2026-12-18T12:00Z: **125 runs, 127 attempts** (run 48740732431 ran three times), 112 green, 13 red.

`red-attempt-annotations.tsv`: the 137 annotations of every job of the 15 red attempts. GitHub keeps
at most 10 error and 10 warning annotations per step and 50 per job. The most any job held was 20.
The re-attestation step's retry lines are warnings and reached 10 in both attempts of 2026-12-11, so
some retry lines are not kept; its final failures are errors, 6 and 5, each matching the digest
count of that attempt's lifecycle line, so none of them was cut.

| Red attempts | Cause in their annotations |
| --- | --- |
| 12 | not the re-attestation, one run each: GitHub API rate limits (4), the Pages deployment or its read-back (2), the drill image's revoked digest, moved tag or over-tier exception (4), the KEV outage drill (1), the Dependabot alerts read (1) |
| 2 | the re-attestation: run 48740732431, attempts 1 and 2 (attempt 2 also hit the Pages artifact name below) |
| 1 | run 48740732431, attempt 3: the Pages artifact name (fixed since by its `run_attempt` suffix); its re-attestation was green and its lifecycle applied |

No red attempt names an unscanned digest, a failed VEX compile or an unreadable definition in its
scan step (grep for `unscanned`, `not scanned`, `scan failed`, `VEX compile failed`: 0).

**The hold fired twice in 100 days, both on 2026-12-11.**

## What it held, and on what evidence

| Attempt | Lifecycle step | Its line |
| --- | --- | --- |
| 1 | failed 08:32:59Z | 1 action withheld; 6 digests failed |
| 2 | failed 10:36:06Z | 1 action withheld; 5 digests failed |
| 3 | green 20:12:54Z to 20:12:58Z | applied |

`issue-events-2026-12-11.tsv`: the one lifecycle action of that day was the close of #460
(CVE-2026-137181, openfga in Grafana's server), closed by `github-actions[bot]` at 20:12:57Z and
labelled `resolved:accepted` at 20:12:58Z. The bot made no other issue event that day.

`issue-460-close-comment.txt`: the close cites every supported digest of that day, seven:

- **covered** on Grafana's two platform manifests `b2ce3f12aabe` (amd64) and `00ff7767071e` (arm64),
  by the accepted-risk exception in `triage/accepted-risk/grafana.yaml` (the transfer to
  grafana/grafana#140218);
- **absent** from cert-manager-cainjector `7b40556a60db`, cert-manager-controller `ab837f5f17c2`,
  cert-manager-webhook `9a625e9e2313`, hardened-app `dbdd4659da29`, valkey `3497351afdab` and
  valkey-compat `d061303d78af`.

`grafana-index-b6974949418c.json`: the image index `grafana@sha256:b6974949418c…`, read from the
registry, holds exactly those two platform manifests, so it is Grafana's supported digest that day
(13.1.11, released by #514 at 01:16Z).

## The failed digests, by kind and by whether the lifecycle reads them

Each failed digest writes one final error naming its kind (`openvex` or `vuln`) and the index or
manifest it failed on; a `vuln` failure names a platform manifest, matched to its index by the
attempt's list of failed digests (one per repository and attempt, except Grafana in attempt 1,
where `21a685eeeb83` is the one `vuln` line and `617c90bfc75e` the one index not named by an
`openvex` line).

| Attempt | Failed digest | Kind | Supported that day |
| --- | --- | --- | --- |
| 1 | grafana `b6974949418c` | openvex attestation | **yes** |
| 1 | grafana `9228cff90ec4` | openvex attestation | no |
| 1 | grafana `b140a963dd62` | openvex attestation | no |
| 1 | grafana `617c90bfc75e` (manifest `21a685eeeb83`) | scan report attestation | no |
| 1 | cert-manager-controller `e64424d8170b` (manifest `666d085da69c`) | scan report attestation | no |
| 1 | cert-manager-webhook `77967933a837` (manifest `ca47e0e6b671`) | scan report attestation | no |
| 2 | grafana `b6974949418c` (manifest `b2ce3f12aabe`) | scan report attestation | **yes** |
| 2 | cert-manager-webhook `9a625e9e2313` (manifest `807cb5e934be`) | scan report attestation | **yes** |
| 2 | cert-manager-cainjector `d5066fc5f4c8` (manifest `c0cb400205e8`) | scan report attestation | no |
| 2 | cert-manager-controller `d50d7954bda4` (manifest `682a32e908bb`) | scan report attestation | no |
| 2 | valkey `b97a59f74c71` (manifest `2c99cc164e8b`) | scan report attestation | no |

**Attempt 1.** Every supported digest's scan reports were attested; the one supported failure was
Grafana's OpenVEX document. The close of #460 rests on attested scan reports and a merged
exception (Req 6.54 names attested scan reports, attested SBOMs and merged triage artifacts; the
OpenVEX attestation is none of them). None of the six failures touched its evidence, and it was
held for 11 h 40 min (08:32:59Z to 20:12:57Z).

**Attempt 2.** Two supported digests' scan reports were not attested: Grafana's, where #460 is
covered, and cert-manager-webhook's, where it is absent. Both are cited by the close, so its
evidence was not attested that attempt.

**In all: 9 of the 11 failed digests of that day are no evidence of any lifecycle action** (an
OpenVEX failure, or a digest no tag of a supported release points at).

## What this says about the track's drafted answer

The spec drafted the hold as "every issue that names the failed digest's repository, since an
issue's evidence is every supported digest of the images it names (Req 6.52, 6.56)". The premise
does not hold for a close: `Lifecycle` (`triage/rescan/lifecycle.go`) proves absence and coverage
over every supported digest of the catalogue (`examined`), as Req 6.52 ("in no supported digest's
attested scan report") and Req 6.53 ("on every supported digest whose attested scan report lists
it") ask, and #460's comment cites all seven. In attempt 2 a hold by repository would have held
#460 for Grafana, but had only the webhook failed, it would have closed #460 citing a webhook
report that was not attested. Req 6.56's grade reads only the named images' SBOMs; the close
itself does not.

A reopen (Req 6.57) cites only the digests on which the finding is reported again. A relabel takes
a stale resolved label off an issue that stays open, and cites no report.

## The same shape in the tool

`Lifecycle` keeps every open issue open when any supported digest was not scanned completely
("incomplete evidence today: …; absence cannot be read"), for the same reason: absence over the
catalogue cannot be read without every report. In these 125 runs no red attempt named an
unscanned digest.

## Reading an earlier attested report (measured 2026-12-18 for slice 1.5)

From the devcontainer, whose firewall blocks `rekor.sigstore.dev` and `tuf-repo-cdn.sigstore.dev`
but lets ghcr.io and GitHub's API through; cosign v3.1.2 (the rescan installs its pinned cosign
through `scripts/install-tool.sh`).

| Read of `ghcr.io/mm-weber/dhc/grafana@sha256:b2ce3f12aabe…` (the amd64 manifest of Grafana's supported digest on 2026-12-11) | Result |
| --- | --- |
| `cosign verify-attestation --type vuln --certificate-oidc-issuer https://token.actions.githubusercontent.com --certificate-identity <the re-attester's identity> --offline --trusted-root trusted_root.json`, the root read through `gh api repos/sigstore/root-signing/contents/targets/trusted_root.json` | exit 0, one attestation, signed by `rescan.yml` on `refs/heads/main` |
| the same with `--offline` and cosign's own root | exit 1: `error updating to TUF remote mirror: tuf: failed to download 13.root.json` from `tuf-repo-cdn.sigstore.dev` |
| the same without `--offline` | exit 1, the same TUF error |

So with the attestation's own bundle, verification needs no call to the transparency log, and
`--offline` keeps cosign from asking it: the outage of 2026-12-11 (uploads to the log failing)
would not stop the read. Cosign still loads its trust root from Sigstore's TUF mirror unless a
root is handed to it; the rescan's existing verified reads (`fetch-sboms.sh`, the re-attestation's
read of the previous document) load it the same way.

`grafana-b2ce-vuln-predicate-fields.json`: the fields of that attestation's predicate
(`https://cosign.sigstore.dev/attestation/vuln/v1`, written by `trivy convert --format cosign-vuln`
and `scripts/fill-scanner-db.sh`): `scanner.version` 0.77.0; `scanner.db.version`
2026-12-15T01:13:46.649904606Z, the database's update time; `scanner.result`, the whole Trivy
report (made 2026-12-15T02:05:34Z); `metadata.scanStartedOn` and `metadata.scanFinishedOn`, both
2026-12-15T02:13:36.914014438Z, the time `trivy convert` made the record, seconds before it was
signed. The time Rekor logged the attestation is in the bundle annotation of the `.att` layer,
which `cosign verify-attestation` does not print; the record's own time is inside the signed
payload, so the lifecycle names that one (FR-5 as worded on 2026-12-18).

(The attestation read is of 2026-12-15: read from the registry on 2026-12-18, no tag of
Grafana points at `b6974949418c…` any more; `13.1.11-alpine3.23`, `13.1-alpine3.23` and
`13-alpine3.23` point at `1c2e44bfa941…`, a later build, so the daily re-attestation no longer
replaces this one.)
