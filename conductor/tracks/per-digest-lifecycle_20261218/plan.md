# Implementation plan: A failed re-attestation holds back only the findings its evidence bears on

**Track ID:** per-digest-lifecycle_20261218
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-18
**Status:** [x] complete: phase 0 #561 (3508e8c), phase 1 #567 (f7a0fed9); the first two rescans on main read on 2026-12-21

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the track and task 26.3; the owner confirms by merging and answers the open questions by review, or leaves them as drafted. Phase 1 measures first, puts the drafted answers to the owner with the measurement, then builds test first: the orchestrator dispatches a RED agent for one failing case and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md).

## Phase 0: the track (this pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`; task 26.3
- [x] **0.2** The pull request; the owner merges (checkpoint) (#561, merged 2026-12-18 as 3508e8c)

## Phase 1: measured, then built (one pull request)

Dependency: phase 0 merged, the owner's go. Task 26.3.

### Tasks

- [x] **1.1** Measured first: every run with a failed re-attestation, the actions it held, each action's evidence (2026-12-18: `data/per-digest-lifecycle-2026-12-18.md` and its folder; 125 rescans since #189, the hold fired twice, both on 2026-12-11, each on the close of #460; the first touched none of its evidence)
- [x] **1.2** The owner's answer to how wide a hold is, with the measurement (2026-12-18, after the second council: 1 C, the latest attested report as each manifest's evidence, B's narrowing as its first slices; 2 no earlier report for a digest not scanned; 3 the close comment's size as task 26.4); the spec rewritten to it before any test
- [x] **1.3 RED and GREEN, B's narrowing in the tool (FR-2), one case each:**
  - [x] **1.3a** (5638d467, 7a761aa1) the tool reads the re-attestation record; a scan report failure on a supported digest, no earlier report given, keeps the close of a finding absent there, its reason naming the manifest (a close cites every supported digest, so without an earlier report every close waits, as today)
  - [x] **1.3a2** (a6e4d2a4, 3aad4074) a complete scan whose re-attestation failed at `definition unreadable` (the re-attestation reads the build record apart from the scan, so a passing failure of that read leaves nothing attested) keeps the close as 1.3a does
  - [x] **1.3b** (8d53d543; a guard, proved by mutation: the block widened to any failed step fails all four OpenVEX steps) an OpenVEX failure on a supported digest keeps nothing
  - [x] **1.3c** (5b980a5d; a guard in the loader's suite, proved by mutation: the record matched by repository alone fails it) a failure of a digest not supported keeps nothing
  - [x] **1.3d** (5cd40ed6, 061b77a8) a closed issue whose only sighting is on a manifest without evidence is not reopened, the held reopen kept by name, its resolved label left; that a kept issue's stale label is still taken off on a failure day is held in the workflow's cases (1.5), where the apply step held relabels
- [x] **1.4 RED and GREEN, the latest attested report (FR-3, FR-4, FR-5), one case each:**
  - [x] **1.4a** (7d414bfe, 6fdbff10) an earlier attested report that agrees with the day's scan on the finding counts: the close applies, its comment naming the report's manifest, time and versions
  - [x] **1.4b** (6a2c1ad0, b5620c3c) held per finding (FR-4): on the failed digest, an earlier report that disagrees with the day's scan on one finding (reported where the day's scan has it absent) and agrees on another: the first close kept, its reason naming the manifest, the second applied
  - [x] **1.4b2** (b06d425c, b65f7d0a) a suppression of another kind or source counts as disagreement
  - [x] **1.4b3** (77e35790, cb59cba4) the comparison both ways: a finding the day's scan names (suppressed) that the earlier report does not name counts as disagreement, so a close never cites the day's unattested coverage (found by the GREEN agent of 1.4b)
  - [x] **1.4a2** (bc12ea2b; a guard, proved by mutation: the line taken out of `closeCovered` fails it) a covered close names the earlier report it counted, as an absent close does
  - [x] **1.4c** (1e9aca72, ef30e29c) an earlier report whose database predates the issue's filing day keeps (compared by UTC day, as FR-3 says)
  - [x] **1.4c2** (7badd14a, 70c0d4b8; the workflow's `gh issue list` asks for `createdAt` in 1.5) the issues are read with their filing time (`createdAt` of `gh issue list`, read into `CVEIssue.Filed` by `ParseIssuesJSON`)
  - [x] **1.4c3** (800d42f9, 897f12df) an issue whose filing time is unknown or unreadable: an earlier report does not count for it (fail closed)
  - [x] **1.4d** (b9fa5f72, 77c22550) a closed issue whose finding an earlier report and the day's scan both report reopens
- [x] **1.5 The read and the wiring, test first:**
  - [x] **1.5.0** measured first (b5aea915): the read verifies offline from the attestation's own bundle, with no call to the transparency log; cosign still loads its trust root from Sigstore's TUF mirror; the predicate's fields (`data/per-digest-lifecycle-2026-12-18.md`, last section)
  - [x] **1.5a** (4b421fd9 to 32631b86, three cases, each RED then GREEN; run by validate since 9aa804f4) `scripts/read-earlier-reports.sh <root> <enumeration.tsv> <reattest.jsonl> <out-dir>` and its suite, cosign stubbed: for each supported digest the record names as failed at its definition or its scan reports, each of its platform manifests read through `cosign verify-attestation --type vuln --offline` with the identities of the roles that attest `vuln`, the bare predicate written to `<out>/sha256-<hex>.vuln.json`; nothing read for any other digest; an attestation that does not verify named and skipped
  - [x] **1.5b** (6b32abc2, 4c9068a0; the refusal of a predicate that does not parse guarded in 0a223474, proved by mutation) the loader: the predicate files read into `Earlier` (`scanner.result`, `scanner.version`, `scanner.db.version`, `metadata.scanFinishedOn`)
  - [x] **1.5c** (5d1dab09, dea239d1; the empty list written as a list guarded in ed7ed819, proved by mutation) the tool lists the actions it held on missing evidence apart from the rest (`held` in `actions.json`), for the apply step to name; a digest not scanned completely stays an ordinary keep (the re-attestation skips such a digest before its definition is read, so it never carries a failed line)
  - [x] **1.5d** (c4188b5c, 60d10f69) `rescan-lifecycle` takes `--reattest-record` (required: no record, no actions, refused by name) and `--earlier`
  - [x] **1.5e1** (c5b9cd6e; a guard, proved by mutation: skipping the bad line fails it) the loader refuses a record whose last line is cut off by name (a guard: the read of the record moves from the apply step's jq, held by rule R6 of `lint-rescan-reads.sh`, to `inputs.LoadReattestRecord`)
  - [x] **1.5e2** (0f37c85f, a515214a) `rescan-lifecycle` prints one `::error::issue lifecycle: #<n> (<id>) held: <reason>` line per held action, exit 0: on such a day the re-attestation step has already failed the run, naming the digests; the apply step then needs no hold of its own
  - [x] **1.5e-L1** (abb7fa11, 8f930b4f) the decision after the re-attestation, handed `--reattest-record` and `--earlier`; the read step `lifecycle_earlier`; the apply step's catalogue-wide hold removed; the summary counts the held actions; rule R6 of `lint-rescan-reads.sh` holds that the decision is handed the record, its part that ran the apply step's jq read of the record (cases 65 to 79 of its suite) retired, held now by the Go tests of slices 1.5d and 1.5e1
  - [x] **1.5e-L1b** (463a951a; a guard, proved by mutation in a copy of the tree: the check taken out fails exactly case 65b) a decision step that calls `cmd/rescan-lifecycle` nowhere is refused
  - [x] **1.5e-L2** (7966eb48, 14e65943) the decision step runs after step `reattest`, in its job (case 65c)
  - [x] **1.5e-L4** (73545f5b, 5c602c07) the issue list asks for `createdAt` (case 65d)
  - [x] **1.5e** the workflow (the parts above): `gh issue list` asks for `createdAt`; the read step after the re-attestation; the decision step after it; the apply step's catalogue-wide hold removed, the run still failed naming the held actions; the workflow lints' cases first
- [x] **1.6 The documents and the record:** the design's D2 passage with a dated note; the manual's lifecycle section; ledger rows 6.52, 6.53, 6.57; the LOG entry; tasks 26.3 and 26.4; the drill on the pull request (FR-6)
- [x] **1.8 The older reopen rule for a digest not scanned completely (FR-4b), at the owner's word of 2026-12-18 on #567, test first:**
  - [x] **1.8a** (6ab05d3f, 3273ee26) a sighting in the reports of a digest the re-attestation skipped holds the reopen, named and in `held` (`TestLifecycle_PartialScanBlocksClosesNotReopens` brought to the pipeline's real input: such a digest always carries a skip line)
  - [x] **1.8b** (545e5895; a guard, held by 1.8a's GREEN, proved by mutation: the earlier report ignored fails it) with an earlier attested report of that manifest that agrees, the issue reopens
  - [x] **1.8c** (f388a797, 293d063c) `read-earlier-reports.sh` reads the earlier reports of a supported digest the record names as skipped
  - [x] **1.8d** (b05d3f08) the documents: the manual, the design's note of 2026-12-18, ledger row 6.57, the LOG entry; the pull request's description
- [x] **1.7** The pull request; the owner merges (checkpoint) (#567, merged 2026-12-19 as f7a0fed9)

### Verification (orchestrator)

- [x] (on #567, every check green) Every suite green; `scripts/render-verification.sh --check .` and the lints as validate runs them, green

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-18 | 1.6 | FR-3's database bound worded for a close only | Found by the documents agent: the code (1.4c) bounds a close by the issue's filing day, and a reopen needs agreement only; an earlier report that reports the finding knew it, so the bound adds nothing there, while an absence the bound guards against is only a close's claim | The spec's FR-3 says "for a close" |
| 2026-12-18 | 1.5e1 | The first mutation run of the guard failed to build, not at the guard (`i` left unused when the error return became `continue`), and was read as a proof before the commit c5b9cd6e | The orchestrator's filter kept the line `FAIL ... [build failed]` and missed that no test had run | Redone in a scratch copy with `_ = i; continue`: it builds and the guard fails at its assertion ("... reattest.jsonl: no line for ...", no `:2:`), so the commit's claim holds; the five other mutation proofs of this track were checked to name a failing test, not a build failure |
| 2026-12-18 | 1.5.0 | FR-5 reworded: "the time it was attested" became "the time its signed record was made" | Measured: `cosign verify-attestation` prints the verified envelope, not the time the transparency log recorded it (that sits in the `.att` layer's bundle annotation); the predicate's `metadata.scanFinishedOn`, set by `trivy convert` seconds before signing, is inside the signed payload | The spec's FR-5 says so; the close names that time |
| 2026-12-18 | 1.3d | Found, not changed: a digest not scanned completely is skipped whole by the re-attestation, so its scanned manifests' reports are not attested either, yet `TestLifecycle_PartialScanBlocksClosesNotReopens` reopens on them ("positive evidence from the manifest that was scanned still reopens"); after 1.3d a failed digest's sighting does not reopen and a skipped digest's does | A rule older than this track, chosen as a reopen needing only positive evidence; Req 6.57 reads "attested scan report" | Put to the owner with the pull request; not changed here |
| 2026-12-18 | 1.3e | Slice 1.3e (one failed digest keeps one finding's close and applies another's) moved into 1.4b | Found while briefing it: a close cites every supported digest, so a digest without evidence keeps every close; only an earlier attested report can tell one finding from another | 1.4b; FR-4's acceptance worded to it |
| 2026-12-18 | 1.2 | No age limit on an earlier attested report, though the second council's verdict named one ("at most N days old") | An earlier report counts only where the day's scan agrees on the finding, so its age adds no check the day's scan does not make; and under track attest-on-change an unchanged manifest keeps a report attested weeks earlier as its normal evidence, which an age limit would refuse every day | Put to the owner in the report of this change; the limit can be added as its own slice if wanted |
| 2026-12-18 | 1.3 | B is built as the first slices of C, not as an end state | The second council: once reports are attested only on change, "attested today" is false for most manifests by design, so a hold keyed on it alone would keep every close | As the plan above |
| 2026-12-18 | 1.2 | The drafted answer to open question 1 (a hold by the failed digest's repository) is withdrawn before the owner answers | Its premise, that an issue's evidence is the supported digests of the images it names, holds for Req 6.56's grade but not for the close: `Lifecycle` proves absence and coverage over every supported digest (Req 6.52, 6.53), and #460's close cites all seven; a hold by repository would close on a report that was not attested | Put to the owner again with the measurement and every option, before 1.3 is written |

---
