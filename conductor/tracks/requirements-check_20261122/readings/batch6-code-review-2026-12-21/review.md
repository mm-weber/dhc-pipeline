# Review of lows-batch6-code (b94fcc11) against origin/main, 2026-12-21

Read-only review. All runs were in copies under `/workspace/tmp/dhc-lows-batch6-20261221/scratch-review`: `repo/` is the branch, `main/` is origin/main. The four changed suites pass on the branch and the three changed lints pass on the real tree.

**Result: 0 blocking, 5 should fix, 6 nits.** On the branch as it stands, no input tried wrote a wrong "equal" or two verdicts.

## Blocking

None. S1 is the closest: it breaks Req 2.16, but it fails closed (a red leg, nothing published) and needs a malformed document signed by an identity we admit.

## Should fix

**S1. The comparator exits without a verdict where main gives one.** scripts/package-set-diff.sh:201 (guard at :196)
- The guard checks only that `components` is a list. An entry `project` cannot read (a number or string, a purl that is not text, a malformed `properties`) makes jq fail, and `set -e` ends the script with exit 5 and an empty verdict file.
- Two cases gave a verdict on main and give none now:
  - rebuilt amd64 and arm64, published amd64 only, amd64's list is `[1,"x"]`: main says platform-set-differs, the branch exits 5.
  - amd64 has no attestation, arm64's list is `[1]`: main says attestation-unreadable, the branch exits 5.
- With equal platform sets and only that fault, main exits 5 too.
- build.yml:457 runs under pipefail, so the leg fails and the image is not published. Req 2.16 asks for a publish whenever equality is not shown, and the amendment note (requirements.md:102) says today's publishing cases still publish.
- It also makes docs/user-manual.md's new troubleshooting row untrue: it lists "a malformed attested document" as a cause of DIFFERENT.
- Fix: treat a failing `project` on the published side as unreadable, with a test for each case.
- Show: `PSDX=/workspace/tmp/dhc-lows-batch6-20261221/scratch-review/repo/scripts/package-set-diff.sh bash /workspace/tmp/dhc-lows-batch6-20261221/scratch-review/probe.sh` and the same with `probe2.sh`; put `main` for `repo` to compare.

**S2. No test holds that a document without a components list prevents "equal".** scripts/package-set-diff.sh:197, scripts/package-set-diff_test.sh case 14
- Case 14 has differing platform sets, and that reason hides the flag. With `any_unreadable=1` removed from the new branch the whole suite passes, and the mutant writes `verdict=equal` for amd64 without a list beside an equal arm64: a publish wrongly suppressed.
- Fix: a case with equal platform sets, one document `{}`, the other platform equal, expecting attestation-unreadable.
- Show: `cd /workspace/tmp/dhc-lows-batch6-20261221/scratch-review/mut-equal && bash scripts/package-set-diff_test.sh | tail -1; PSDX=$PWD/scripts/package-set-diff.sh bash /workspace/tmp/dhc-lows-batch6-20261221/scratch-review/probe2.sh`

**S3. The continue-on-error rules are tested with `true` on one later step only.** scripts/lint-release-steps.sh:153 and :294, scripts/lint-release-steps_test.sh cases 10 to 12
- The rules themselves are right: `true`, `"true"`, an expression and an empty value are refused; `false` and `'false'` are accepted.
- These mutants pass the suite: `if coe is True:` and `if rcoe is True:` (an expression is let through), `steps[scan:scan+2]` (only the scan and the next step are judged), and refusing a literal `false`.
- Fix: add an expression, a literal `false`, and the key on a step further down.
- Show, in a fresh copy of `repo/`: `sed -i 's/if coe is not False and coe != "false":/if coe is True:/' scripts/lint-release-steps.sh && bash scripts/lint-release-steps_test.sh | tail -1`

**S4. A substitute named `none` passes.** scripts/lint-workflow-policy.sh:194
- `none` is in the options, so `triage.drills.none` is accepted, by this lint and by lint-policy-schema.sh. Req 7.7 asks for a substitute "for every drill option other than none and for no other name". docs/lanes.md:241 ("to the same names, both ways") is untrue for this case.
- Fix: `if entry == "none" or entry not in options`, with a test and a message that fits.
- Show, in a fresh copy: `sed -i 's|^    kev-synthetic: https|    none: https://x.invalid/a\n&|' catalogue-policy.yaml && bash scripts/lint-workflow-policy.sh; echo $?` prints 0.

**S5. The ledger is not updated on this branch.** docs/live-evidence.md:83, :91, :232, :235
- Spec item 10 (slice 78) puts rows 2.16, 2.26, 7.7 and 7.10 in this pull request. The branch does not touch the file. Row 2.26 still says "five steps" and names conditions only; the lint counts nine and now refuses continue-on-error too.
- The docs branch's row 2.16 says the script "stops at the first unreadable platform" until this pull request, which becomes untrue on merge. The F86 drill result can only be added once it has run.
- Show: `git -C /workspace/repos/dhc-pipeline/lows-batch6-code diff --stat origin/main...HEAD -- docs/live-evidence.md` (empty); `cd /workspace/tmp/dhc-lows-batch6-20261221/scratch-review/repo && bash scripts/lint-release-steps.sh | head -1`

## Nits

- **N1.** scripts/package-set-diff.sh:174: no test has a published platform that was not rebuilt. Removing the guard line passes the suite, and so does skipping the platform-set rule in that direction (the mutant that clears `sets_differ` when the published side has more). The branch itself answers platform-set-differs. Show: `sed -i '174d' scripts/package-set-diff.sh && bash scripts/package-set-diff_test.sh | tail -1` in a copy.
- **N2.** scripts/package-set-diff.sh:196: weakening the check to `.components != null` passes the suite; no test has `components` as an object. Show: that edit in a copy, then the suite.
- **N3.** scripts/lint-rescan-reads.sh:980-981 (R11): only `page` inside an `echo` is tested. A rule that knows `page` alone, or uses `match` for `fullmatch` (which lets `page=$(...) || true` through), passes the suite. Show: `sed -i 's/SWITCH_READ.fullmatch/SWITCH_READ.match/' scripts/lint-rescan-reads.sh && bash scripts/lint-rescan-reads_test.sh | tail -1` in a copy.
- **N4.** scripts/lint-rescan-reads.sh:981: R11 refuses two harmless forms, `page="$(scripts/release-policy.sh . page)"` and the plain assignment with a trailing comment, and says the exit code "can be lost", which is not so there. The header does say "exactly", so this is strictness and not a hole. Show: either edit to rescan.yml in a copy, then the lint (exit 1).
- **N5.** scripts/lint-rescan-reads.sh:415: the list of what R11 does not find leaves out a swapped switch, `page=$(scripts/release-policy.sh . provenance)`. The lint exits 0 on it, and the page would go dark without an error. Show: that edit in a copy, then the lint.
- **N6.** .github/workflows/validate.yml:236 and :249-253: the step name lists the findings without F47, and the comment on the release rule names conditions only, not continue-on-error. Show: `sed -n '236p;249,253p' /workspace/repos/dhc-pipeline/lows-batch6-code/.github/workflows/validate.yml`

## Checked and right

- **Comparator**: two unreadable platforms, both named, one verdict; a platform missing on either side, platform-set-differs with the shared one compared; disjoint sets, a duplicate platform and an index without manifests, platform-set-differs; an empty published list against a filled one, different. Two empty lists are equal, as on main. `null`, `{}`, `[]`, text and a number as the whole document, attestation-unreadable.
- **Switch step**, its own text run with `bash -e`: good values exit 0 with both outputs; `page: yes` and `provenance: reprot` each exit 2 with the reader's error and no output written.
- **Drill rule**: a missing entry and an extra entry are refused by name; turning off either direction, the `none` exemption or the rescan.yml limit turns a test red. An entry without an address passes this lint but is refused by lint-policy-schema.sh.
- **Precedence of reasons** and the flag for a missing attestation: each mutation turns a test red.
- **e2e pattern**: matches test/go.mod and test/go.sum, not test/go.mod.bak, test/go.work or xtest/go.mod; the workflow has no path filter that would stop it.
- **Docs**: the other changed sentences agree with the code, the "six lines" of lint-release-steps.sh included. No added em-dash.

## Not checked

- cert-manager's rendered CRDs, the Kyverno gate on them and the e2e upgrade path: the chart was not pulled or rendered here. The key is the one the e2e's kept ExtraArgs already sets.
- How GitHub itself treats a quoted `'false'` in continue-on-error.
