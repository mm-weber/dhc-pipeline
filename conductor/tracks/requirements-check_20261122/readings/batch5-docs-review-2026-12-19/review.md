# Review of d6c173dc (lows batch 5 documents), 2026-12-19

Commit d6c173dc, parent 78aa5357 (origin/main), worktree /workspace/repos/dhc-pipeline/lows-batch5-docs. Read-only review: nothing was changed. Line numbers are the commit's unless marked "78aa535".

Result: 2 blocking, 5 should fix, 6 nits.

## Blocking

### B1. docs/user-manual.md:3520-3521: check-removed.sh does not take its repositories from `image:`

- Text: "the rescan takes its repositories from it (`enumerate-catalogue.sh`, `check-visibility.sh`, `check-removed.sh`, `check-inactive-digests.sh`)".
- What is wrong: check-removed.sh's repositories are the policy file's removed list. It reads `image:` only to leave out a removed repository that a current definition still publishes to. Its header says the opposite of the sentence.
- Evidence (`git -C /workspace/repos/dhc-pipeline/lows-batch5-docs show d6c173dc:scripts/check-removed.sh`):
  - :5-10: "The other daily checks build their repository list from image/*/image.yaml, so a repository that left the tree is scanned by none of them; ... catalogue-policy.yaml's removed list names every pair (definition, repository) that left, read through definition-lib's removed_pairs."
  - :12-14: "one a current definition still publishes (an image: line read through published_repository) is said so in one line and not asked".
  - :65 `pairs=$(removed_pairs "$ROOT")`; the `image:` loop at :73-80 only fills `published`, the skip list.
- Fix: take check-removed.sh out of the list, or say it reads `image:` to skip a removed repository a definition still publishes to.

### B2. docs/user-manual.md:3522-3523: definition-of.sh does not find a digest's definition by `image:`

- Text: "and finds a scanned digest's definition by it (`definition-of.sh`)".
- What is wrong: definition-of.sh reads the definition's directory name from the digest's BuildKit provenance statement (`vcs:localdir:dockerfile`, which must be `image/<dir>`), and only then checks that `image/<dir>/image.yaml`'s `image:` is the repository. It never finds the definition by `image:`: two definitions share one repository.
- Evidence:
  - scripts/definition-of.sh:4-8: "Two definitions can publish to one repository (image/valkey-compat publishes to .../valkey), so the repository name does not say it. The BuildKit SLSA provenance statement each platform of the index carries does." The field: :18-20. The check against `image:`: :239-241.
  - .github/workflows/rescan.yml:277-279: "The definition (the directory under image/) is read from the digest's build record, never taken from the repository's name (F25)".
- Why it matters beyond the wording: the paragraph's last sentence (:3540-3543) says a backend is a drop-in when it "keeps these five parts readable where these readers look for them". The rescan looks for the directory name in the image's build record. A backend whose provenance carries no `vcs:localdir:dockerfile` of the form `image/<dir>` makes definition-of.sh refuse, and the rescan then records every platform manifest of that digest as unscanned and fails the run (rescan.yml:289-295). That is the one place in this list where a swapped backend breaks the rescan, and the new text points the reader at `image:` instead.
- Fix: move definition-of.sh to the bullet "The directory name": the rescan reads it back from the digest's BuildKit provenance (`vcs:localdir:dockerfile`, `definition-of.sh`) and holds it to `image:`.

## Should fix

### S1. The decision record says four fields; the manual names five

- docs/user-manual.md:3506 "five parts of the definition", :3534-3538 "*The source stanza*", :3541 "these five parts".
- The record says four: conductor/tracks/requirements-check_20261122/spec.md:475 (F42 one-liner: directory name, `image:`, `tags:`, `vars.VERSION`), spec.md:488 (item 2: "The paragraph names the four fields ... keeps those four fields readable"), low-findings.md:328 ("the option's three fields ... and a fourth since #531"). The source stanza is in the commit message only.
- The bullet itself is true: scripts/check-authenticity.sh:98-125 reads the `# authenticity:` marker, then the `git+https://...#<tag>` source with `checksum:`, or the `${target.arch}` url template, the per-architecture pins and `SEMVER_VERSION`. The finding's own reader list had it (low-findings.md:317, "scripts/check-authenticity.sh:90-94 loop over definitions").
- Fix: record it in spec.md:475, spec.md:488 and the sheet's F42 line, or drop the bullet. As it stands the pull request goes beyond what the decision line records.

### S2. test/e2e/doc.go:6-7: without DHC_E2E=1 no cluster is created

- Text: "When E2E_KUBECONFIG is not set, as in a local run, sigs.k8s.io/e2e-framework creates an ephemeral kind cluster and deletes it after the run."
- What is wrong: test/e2e/e2e_suite_test.go:59-62 runs the suite cluster-free and returns before either cluster branch when DHC_E2E is not 1. CI itself has such a run: .github/workflows/validate.yml:729-740 runs `go test ./...` in test/, ./e2e/ included, with neither variable set ("./e2e/ runs cluster-free here (DHC_E2E unset ...)"). So the sentence is false for plain `go test ./...`, the run most readers of a package comment make.
- design.md:1879-1882 says the same thing but is not misleading: the DHC_E2E entry follows at :1884-1886.
- Fix: "With DHC_E2E=1 and E2E_KUBECONFIG not set, as in a local run, ...; without DHC_E2E=1 the suite creates no cluster."

### S3. spec.md:489, end of item 3: the reason for keeping design.md:2421 (78aa535 :2397) is half right

- The reason recorded: ":2397 records what cluster A stated on 2026-08-21, the day before 2.20 took its present sense (2026-08-22), so its numbers are that day's".
- The archive:
  - On 2026-08-21, 2.20 was the arm64 precondition: "for every platform their definitions declare" under "WHILE release-time scans and scheduled rescans cover every platform manifest of every published index" (docs/archive/reviews/2026-08-21-cluster-a-independent-review.md:437-438, :459-464). That matches the sentence's 2.20.
  - On 2026-08-21, 2.22 was the re-point of the ten legacy tags (same file :96-100), and the rescan's per-platform criterion was 2.18 (:239).
  - 2.22 became the enumeration on 2026-08-22 (docs/archive/reviews/2026-08-21-cluster-a-revision-ledger.md:26, row 1.2: "Req 2.22 replaced by the enumeration criterion"), the same day 2.20 got its present sense (:38 row 1.14, :47 row A6).
- design.md:2421-2429 uses 2.22 in its 2026-08-22 sense ("Req 2.22 makes the rescan enumerate every catalogue tag daily") and records the withdrawal of 2026-08-22. So the paragraph was written on or after 2026-08-22, and its numbers are not one day's: its 2.20 is 2026-08-21's, its 2.22 is 2026-08-22's.
- Does it mislead a reader? Mildly. A reader who follows "Req 2.20" lands on requirements.md:154 ("only ... certificate identities criterion 2.23 admits"), which has nothing to do with scanning, and nothing at :2421 says the number moved; the paragraph speaks in the present tense ("make", "makes"). The F50 note (design.md:442-446) explains the move, but 2,000 lines away and unlinked.
- The second citation holds: the heading at design.md:1489, "Rescan flow (Req 2.20 to 2.24, ...; as specified 2026-08-23, ...)", was written after 2.20 took its present sense, and the rescan runs the daily admission proof (2.24) that applies the identities 2.20 counts. No amendment note in requirements.md:15-100 changes 2.20 after 2026-08-22. Not misleading.
- Fix: correct the recorded reason (2.20 at :2421 is the 2026-08-21 precondition, today 2.1 for every declared platform with 2.8 and 2.22 for the scans), and put to the owner whether :2421 gets a bracket such as "(2.20 in its sense of 2026-08-21; today 2.1, 2.8 and 2.22)". Leaving the sentence as it is stays one of the options.

### S4. docs/CONVENTIONS.md:772 and :775: two version numbers beyond the decision, one set to go stale

- "(1.20.0 today)" repeats scripts/install-tool.sh:62, which Renovate bumps (the `# renovate:` line at :61) without touching CONVENTIONS.md. Nothing holds the two equal, so the next kyverno bump makes the sentence false without any check going red.
- "(1.18.2 today)" is the value of the workspace's Dockerfile, outside this repository (spec.md:492 says so). No check here can read it, and a fork's devcontainer is not this one.
- Neither number is in the option (low-findings.md:757) or in spec item 6's list of what the bullet says.
- The rest of the bullet is true: the pin lives in install-tool.sh, `~/.local/bin` is the manual's form (docs/user-manual.md:3259), the default is /usr/local/bin (install-tool.sh:51). Checked here: `kyverno test policies/tests/` with /usr/local/bin/kyverno 1.18.2 ends "Test Summary: 693 tests passed and 0 tests failed".
- Fix: drop both numbers ("the kyverno version pinned in install-tool.sh"; "the devcontainer may carry an older copy").

### S5. design.md:266-267 and spec.md:490: one release switch is still read outside release-policy.sh

- Clause: "Workflows read the switches at run time with `yq` (since D3: through `scripts/release-policy.sh`, see the D3 correction below)". Spec item 4 gives "The workflows' reads" as build.yml:284, :285, :289, :310, rescan.yml:166-167 and validate.yml:200.
- scripts/render-verification.sh:93 reads `release.provenance` itself, `prov_mode = (whole.get("release") or {}).get("provenance")`, and :80-81 "a mode that is neither, or no key at all, reads as off", the lenient reading D3 removed elsewhere. validate.yml:181-182 runs it (`scripts/render-verification.sh --check`) on every validate run.
- Not listed either, but in line with the clause: scripts/check-visibility.sh:48 reads `public` through release-policy.sh.
- Every switch read in build.yml and rescan.yml does go through the script (`git grep -nE "release-policy\.sh|yq " d6c173dc -- .github/workflows`; yq is left for the registry, image, platforms and tags at build.yml:283, :292, :319, :327). So the clause holds for the release and rescan workflows, and validate's renderer is the exception.
- Fix: name render-verification.sh in spec item 4, and either narrow the clause to the release and rescan workflows or state the exception. The D3 note's "they now come through one reader" (design.md:416) has the same overreach; that sentence is older than this pull request.

## Nits

- N1. spec.md:489 "The decision's own text is not changed" (the commit message: "its own text is kept"): item 4 changes Decision 6's own sentence at design.md:266 in the same pull request. Say "the text F50 names (:146, :164, :168, :190) is not changed".
- N2. design.md:430-431, "since what `--recursive` covers among the children on cosign v2 was never measured here": `cosign sign --recursive` was seen signing the children, attestation manifests included (docs/archive/todo-until-2026-11-21.md:380-383, valkey `9-alpine3.23`, 2026-11-11). What was never measured is `cosign attest --recursive` (docs/archive/reviews/2026-09-09-requirements-vs-implementation-review.md:733, "the fallback shipped without the measurement"). Name the attest form.
- N3. design.md:428-433, "every attestation is an explicit `cosign attest` per target": read alone it covers every attestation of a release, but the provenance attestation is made by actions/attest-build-provenance and unpack-provenance.sh (build.yml:1462-1480). Scope it to the step's SBOM and OpenVEX attestations. The list after it ("the SPDX and CycloneDX SBOMs and the OpenVEX document on the manifest and that manifest's SPDX on the index, then ...") is hard to parse; spec.md:489's "three on each platform manifest, one SPDX per platform on the index and the OpenVEX document on the index" reads better.
- N4. design.md:442-443, "is today 2.8 (the release-time scan) and 2.22 (the rescan)": the 2.20 cited at :190 was the arm64 precondition, scan every platform manifest and then build every declared platform. Its build half is today's 2.1 (requirements.md:138; cluster A ledger row 1.14, "2.1 requires every declared platform"). Adding 2.1 completes the mapping.
- N5. docs/CONVENTIONS.md:379-383:
  - "those a changed VEX statement names": a statement names a repository, and the step builds every definition publishing to it; a `valkey` statement builds valkey and valkey-compat (build.yml:126-131, :150-152).
  - "hardened-app as the canary": the step falls back to the first active definition when hardened-app is inactive (:157-158).
  - "smoke check under `smoke:`": the map is catalogue-policy.yaml's, not the definition's; say so.
  - "never an inactive one, so a pull request that affects none compiles none": the "so" does not follow from the clause before it.
- N6. low-findings.md:114, "each entry below says how": F41's entry (:277-299) has no decided line, rightly, since #529 fixed it; and plan.md:122 counts F41 among "the owner's decisions of 2026-12-18". Say "the six entries", or name F41 as fixed by #529 in both places.

## Checked and holding

- Boxes match the owner's options (F42 1, F50 2, F51 1, F87 1, F59 1, F63 1): low-findings.md:326, :534, :559, :761, :860, :1463; plan.md:122 says the same.
- Dates in UTC, from `TZ=UTC git -C /workspace/repos/dhc-pipeline/main log --date=iso-strict-local origin/main`: #565 78aa5357 2026-12-18T16:50:24Z; #529 b1f9962e 2026-12-15; #531 a723e16d 2026-12-15; #553 aa78c24c 2026-12-17 (Kyverno pinned at 1.20.0); #469 a2af1e34 2026-12-03 (cluster 3.15, plan.md:151); #540 fb73aec6 2026-12-15; #560 b68ecea3 2026-12-18, six `image.yaml` files and not grafana's. #556, #557 and #541 touch no `image/`, `triage/vex/`, `triage/accepted-risk/`, build.yml or `smoke:` (#541's catalogue-policy.yaml change is a comment).
- The 78aa535 line numbers in spec items 2 to 7 and the six decided lines point at what they say. Checked: design :146, :164, :168, :190, :202, :266, :412-425, :1468, :1858, :2397; build.yml :120, :132-153, :154-159, :160-165, :166-178, :186-194, :204, :283-327, :535, :1253, :1376-1380, :1394, :1404-1418; requirements :102, :144, :154, :156, :260, :307; primitives ledger :32; CONVENTIONS :377-379, :765-769; install-tool.sh :51, :62; validate.yml :156-159, :200; user-manual :3259, :3506-3514; e2e.yml :87-90, :171-175; e2e_suite_test.go :75-79, :80-94; LOG.md :5772-5780, :5793-5801, :5810-5819, :5990-5994; rfc-0002 :92-94, :147-148; kyverno track spec :282; compile-vex.sh :66-72, :79, :81, :89; scan-image.sh :61; enumerate-catalogue.sh :59, :64; check-inactive-digests.sh :79; rescan.yml :166-167, :1167, :1172; smoke.sh :98-110.
- F50: the step makes 1 sign call and 4N + 1 attest calls (build.yml:1394, :1404-1406, :1414, :1418), so 9 for two platforms, plus the earlier per-manifest scan report (:1345). The step is unchanged since a723e16 (`git diff a723e16 d6c173dc -- .github/workflows/build.yml` touches only the earlier conversion step), so run 49551704632 ran today's step. 6.36 went into 6.29 (primitives ledger row 5.11), 2.18 into 2.22 (row 5.1), 2.19 into 2.26 (row 5.2), all 2026-08-26 (requirements.md:27, ledger :10); 2.20 got its present sense 2026-08-22 (cluster A ledger rows 1.14, A6).
- F42, apart from B1, B2 and S1: the directory-name, `tags:` and `vars.VERSION` bullets are true (scan-image.sh:61, compile-vex.sh:89, rescan.yml:1164-1172, apply-tags.sh:8-13 takes TAGS from step `meta`, enumerate-catalogue.sh:25-27 and :57-65, check-inactive-digests.sh:77-100, smoke.sh:98-110; drill #532's text at LOG.md:5799-5800); apply-tags is the release's last step (build.yml:1517).
- F87: the job "affected definitions" (build.yml:74-199) does what the bullet says, apart from N5. `scripts/lint-conventions.sh` passes on the commit: "lint-conventions: 74 rules in docs/CONVENTIONS.md, each marked".
- F63: design.md:1879-1882 is true; e2e.yml changed since 09484f6 only in its GOTOOLCHAIN lines (`git diff 09484f6 78aa5357 -- .github/workflows/e2e.yml`).
- test/e2e/doc.go: only the package comment changed (`git show d6c173dc -- test/e2e/doc.go`); `gofmt -l test/e2e/doc.go` prints nothing. Its content: S2.
- Links: plan.md:122's anchor `#plan-24-batch-5-design-and-conventions-added-2026-12-18` matches spec.md:469; the readings link and the sheet links name existing files.
- House style: no em-dash in any added line (the one in the old F87 sentence went); the added text is in full sentences.
- Scope: seven files, the ones spec.md:495 lists. Beyond the six decisions: only the source-stanza bullet (S1) and the two version numbers (S4).

## Outside the diff (older text, not ranked)

- test/e2e/e2e_suite_test.go:52-54 and :76 say the workflow "loaded the private images into" the cluster; e2e.yml:177-189 says images are not loaded (pods pull the index digest from ghcr) and the packages are public since 2026-08-13.
- design.md:416, the D3 note's "they now come through one reader": see S5.
