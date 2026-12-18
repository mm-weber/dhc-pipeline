# Review of 56f32b25 (lows batch 4 documents), 2026-12-18

Read-only review of commit 56f32b25 in `/workspace/repos/dhc-pipeline/lows-batch4-docs` (parent origin/main 3508e8ca), against the owner's decisions in `conductor/tracks/requirements-check_20261122/spec.md`, "Plan 2.4, batch 4", and the readings in `readings/lows-2026-12-18/`. Line numbers are those of 56f32b25 unless a commit is named. Nothing was changed; the only commands run beyond reading were `scripts/lint-carried.sh`, `scripts/lint-smoke.sh` and `sha256sum -c` on the worktree, all read-only.

**Verdict.** Two false statements to fix before merge, both a few words: a merge date in the sheet and one clause of the new comment in validate.yml. Two points should be fixed or recorded, and four nits. The six decisions are all carried out, nothing else was touched apart from one sentence (S2), the F79 renumbering left no stale reference, and the old step name survives only in historical records.

## Blocking

### B1. low-findings.md:1455, F88's status line gives #500 the wrong merge date

- **What is wrong:** "partly fixed by #500 (00ca296, merged 2026-12-08)". #500 was merged on 2026-12-09 (UTC).
- **Evidence:** `TZ=UTC git -C /workspace/repos/dhc-pipeline/main log --first-parent --format='%h %cd %s' --date=iso-strict-local f127ebf~1..c8c1290` prints `00ca2968 2026-12-09T13:22:20+00:00 feat: the log and feed addresses taken from the policy file (Req 7.13, 7.10; task 21.3) (#500)`, after `5a5b63d2 2026-12-09T10:36:18` and `f127ebfc 2026-12-08T15:24:01`. Author and committer dates are the same.
- **Where the error comes from:** the reading `readings/lows-2026-12-18/batch4.md` (F88, "Status today") has the same wrong date, and the status line copied it. The sheet's own line of 2026-12-10 is right ("Since f127ebf, main took #500"). The reading stays as it is, since it is kept unedited. The sheet should say 2026-12-09.

### B2. .github/workflows/validate.yml:175-178, the new comment says allexport and exported functions can be declared

- **What is wrong:** the comment says "a variable that steers a tool (a TRIVY_ or XDG_ name, HOME, BASH_ENV, an exported shell function, allexport) is set nowhere in a workflow unless the section declares it". The lint refuses allexport, and a function exported in a run text, wherever they appear. No declaration lets them through.
- **Evidence:** `scripts/lint-workflow-policy.sh:228-231` says allexport "is refused itself wherever it is turned on". `allexport_error` (:244-249) never reads `decl_env`. The exported-function error at :350-352 has no `decl_env` check either. Compare :346, where a run-text name fails only `if name not in decl_env`. Only a `BASH_FUNC_<name>%%` name in an `env:` block is held to the declaration, through the `steers` pattern (:214, :320).
- **The manual already gets this right:** `docs/user-manual.md:541-543` (scan gate, item 5) says the lint "refuses a function exported in any spelling ... and `allexport` ... wherever it is turned on".
- **Fix:** for example, "a TRIVY_ or XDG_ name, HOME or BASH_ENV is set nowhere in a workflow unless the section declares it, and an exported shell function or allexport is refused wherever it is turned on".

## Should fix

### S1. docs/user-manual.md:342 and :1218, "every definition under `publish_policy: always`"

- **What is wrong:** the phrase reads as if each definition had its own publish policy. There is one switch for the whole catalogue, `release.publish_policy`.
- **Evidence:** `catalogue-policy.yaml:13` `release:` and :29 `publish_policy: on-change`. `scripts/release-policy.sh:67-72` reads `rel.get("publish_policy")`, one value. `build.yml:285` reads it once per run, and :425 hands the same `POLICY` to every matrix leg.
- **Already right elsewhere:** design.md:186 says it correctly ("the `always` policy publishes every rebuild").
- **Fix:** for example, "and every definition when `release.publish_policy` is `always`".

### S2. docs/user-manual.md:453-460, a sentence that is in neither the decisions nor the commit message

- **What it is:** a new sentence under the battery: "Since #530 the `go-rescan` job also runs the step "hand-written Go advisories name functions their modules have (Req 6.69)" ...".
- **Why it matters:** spec.md:464 (F43, item 7) lists three things to change: the battery text, the local block and the scripts table. This sentence is none of them, and the commit message does not name it either.
- **It is true:** validate.yml:804-818 (comment and step); #530 is 9564fe5. The F43 reading noted the gap (batch4.md, F43, "The go jobs").
- **Fix:** add it to spec.md's F43 item and to the commit message as part of F43, or take it out.

## Nits

- **N1. docs/user-manual.md:342 and :1218, the cells overstate F49's rule in one edge case.** The cells say a definition is published unless its package set is proven equal. That is not so when the comparator refuses: exit 2 for a missing docker, cosign or jq, or a local SBOM that does not parse (`scripts/package-set-diff.sh:43-53`). In that case the `psd` step fails under `set -euo pipefail` (build.yml:430-470), the build is skipped, and nothing is published, though equality was never proven. The nightly paragraph the cells link to says so (user-manual.md:957-960). This is the owner's option-1 wording, so it is left as a nit.
- **N2. F88: one quotation of the old step name was not counted.** triage/LOG.md:6300-6301 quotes "workflow schedule + permissions / vs policy file (Req 7.10)", broken across two lines. So low-findings.md:1455 ("quoted 14 times in five files", taken from the reading's line-by-line grep) and spec.md:465's list of historical quotations are one short. Keeping the old name there is right, since it records validate run 49774957841.
- **N3. design.md:114 and user-manual.md:1355, "`github-actions` (the SHA-pinned Actions)".** The same manager also bumps the versioned runner labels. user-manual.md:3665 says "versioned runners (`runs-on: ubuntu-24.04`) through the same manager", and :3758 describes such a runner bump PR. The wording is CONVENTIONS.md:517's, so this is optional.
- **N4. user-manual.md:377, "runs some 120 steps".** A count is the kind of statement F43 was about: it goes stale with every new step. "Over a hundred steps", or no number, would stay true.

## Checked and found right

**1. Every new statement against the code**
- **F54:** `renovate.json5:15` `enabledManagers: ["custom.regex", "github-actions", "gomod", "npm"]`. :606-608 turns off every `package.json` but `test/renovate/package.json`. :620-624 groups the gomod `toolchain` lines. The only manifests are `test/go.mod`, `triage/rescan/go.mod` and `test/renovate/package.json` (`git ls-files`). No current document still says "only" or "every built-in manager is disabled" (git grep outside the track and docs/archive).
- **F55, the refusal path:** `refresh-definition.sh:74` and `refresh-grafana.sh:207` both refuse with exit 1, and the quoted refusal text matches :80.
- **F55, what validate says:** `lint-pins.sh:759` and :849 give "source url states ...", followed by "the definition declares VERSION ...". The step "pin + definition lint against docs/CONVENTIONS.md (Req 1.6, 7.2, 7.4)" is at validate.yml:95.
- **F55, the record and the link:** user-manual.md:3765 records #441 and #442. The anchor `CONVENTIONS.md#upstream-tracking-req-3-adr-0002` resolves to the heading at :511.
- **F79, the step and its order:** build.yml:1089-1100 is the step ("exception tiers against KEV (Req 6.50)", PR only, fetched with `curl --max-time 60`, the error text quoted in the manual). It runs after Grype (:1065) and before the gate (:1102), so it belongs between items 7 and 8 of the old list.
- **F79, the tiers:** `check-exceptions.sh` gives KEV first, then the severity ceiling, then the largest ceiling. It refuses a feed with no list, an empty list, or a count that differs from the list. In the policy: `kev_ceiling: 14d` (catalogue-policy.yaml:302), `aperture: [CRITICAL, HIGH]` (:288), and `scan-image.sh:85-90` passes the aperture as `--severity`.
- **F79, the example:** ledger row 6.59 (live-evidence.md:209) holds drill #313 and run 40021724071 with the quoted line.
- **F49:** build.yml:464-466. `package-set-diff.sh:38-41` names the four reasons. The design.md text (:182-187) matches.
- **F43, counts:** the `conventions` job has 120 steps, 82 or 83 of them a suite. The scripts table has 81 rows, one for each script in `scripts/` (`testdata` is a folder), with no extra row and no duplicate.
- **F43, the seven new rows:** each was read against its script's header and its callers: build.yml:535 and :1253 for smoke.sh; build.yml:1344 and reattest.sh:232 for fill-scanner-db.sh; e2e.yml:211 for check-runner-image-store.sh; go-function-scan.sh:74 for go-candidates.sh; rescan.yml:687 for portability-step.sh.
- **F43, the two examples run:** `scripts/lint-carried.sh` printed `lint-carried: 19 file(s) in 1 carried folder(s) match their recorded checksums (Req 7.14)`, and `scripts/lint-smoke.sh` printed `lint-smoke: 7 active definition(s), each with its smoke check (Req 5.13)`. Both match their rows. Ledger rows 5.13 and 7.14 hold the drill runs the rows cite.
- **F88:** the rest of the comment matches the lint's header (lint-workflow-policy.sh:1-80): cron, dispatch inputs, top-level env and permissions in both directions, and `runs-on`. B2 is the exception.

**2. Scope.** `git show --stat` and a word diff of every hunk show only the six findings, the track files and the readings. S2 is the exception. CONVENTIONS.md is untouched, as decided.

**3. F79 renumbering.** Every reference into the list still points at the right item:
- in the manual: item 6 now says "item 10" (:569), item 8 cites "item 5" (:583), and item 10 still cites "step 6" (:609);
- in lanes.md, which links to items 1, 3, 4 and 7 (:336, :369, :370, :418), all unchanged in meaning;
- README.md, triage/ and the other documents hold no reference into the list (git grep for "item N" and `#build--the-scan-gate`).

**4. F88, where the old name is left.** The old name is gone from every current document and workflow. It remains only in:
- triage/LOG.md:5185, :5369 and :6300;
- the two completed tracks, deliberate-violations_20261025 (spec.md:38) and policy-runs-on_20261210 (spec.md:20, :88, :137), both `"status": "completed"`;
- this track's sheet, spec and readings.

Nothing reads a step name of validate:
- no script or test matches the name;
- `lint-governance-policy.sh:122-123` reads job names only;
- the ruleset requires the job name "yamllint, pin lint, policy tests" (`.github/rulesets/main_sec.json:45`, validate.yml:13).

No current document cites a validate.yml line number after :168 (only docs/archive), so the five-line shift breaks nothing.

**5. Bookkeeping**
- **The 28 status lines:** all present (batches 4 to 7: 6, 7, 7 and 8), each matching its reading's "Status today" and line references (B1 and N2 aside).
- **The counts:** fixed 1, partly fixed 3 and open 24 add up to 28.
- **The readings:** `sha256sum -c SHA256SUMS` reports OK for all five files. `commits-since-f127ebf.txt` has 46 lines, and `git rev-list --count f127ebf..b68ecea3` is 46.
- **Pull requests and merge dates (UTC, from git log on main):** #536 0806c42 2026-12-16, #545 4dc4801 2026-12-17, #544 2026-12-16, #539 2026-12-16, #512 636facb 2026-12-10, #529 b1f9962 2026-12-15, #469 a2af1e3, #457 2026-12-01, #467 2026-12-03, #557 766d877 2026-12-18. All match.
- **The F73, F74 and F77 lines:** checked against `git show 3508e8ca:` of triage/README.md, triage/accepted-risk/README.md, user-manual.md and rescan.yml. All match.
- **The ticked boxes:** batch 3 is all ticked. go-function-presence_20261210 is `completed`, so "Batch 3 is complete" holds. Batch 4's documents box is rightly open.
- **The new anchors:** `spec.md#plan-24-batch-4-manual-and-lanes-added-2026-12-18` and every link in the added text resolve.

**6. House style.** No em-dash in any added line outside the readings (the 293 added lines checked). Three removed lines held one each. The readings are kept unedited by rule.

## Seen on the way (not this commit's problem)

- triage/README.md:184 still says the gate's Trivy "scans it for `HIGH,CRITICAL`". That is the fixed range F79 corrected in the manual.
- docs/lanes.md:296 lists four steps of the `go-rescan` job and not the Req 6.69 step the manual now names.
