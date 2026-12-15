I found two medium findings, a test that stopped guarding a rule and three documents that say more than was measured, plus seven lower ones. The three flags work as the comments say on real Trivy 0.77.0, and an exceptions file still suppresses, so there is no gate regression.

I reviewed the diff 94f63b7..c3a2e32. HEAD moved to c5f6011 ("drill removed") while I worked; its tree is identical to c3a2e32, so everything below applies to the current HEAD. The worktree is untouched. For the Trivy runs I ran the real `scan-image.sh` and `vex-consumer.sh` against Trivy 0.77.0 in `docker run --network none`, on a copy of the m55 database. The target was a docker-save tarball holding Django 3.2.0, scanned with `trivy image --input`.

## Findings, by severity

**1. Medium: case 25 no longer guards the first rule of Req 6.25** (`scripts/lint-accepted-risk_test.sh:294-299`)
- Its fixture is `valid_body` twice, so the two entries share id, path and statement. The new rule also prints "Req 6.25", and `run_case` only greps for "Req 6.25".
- I deleted the id-and-path rule (`lint-accepted-risk.sh:184-189`) and ran the suites:
  - New suite: `all tests passed`.
  - Suite at 94f63b7: `FAIL same id, same path fails: exit 0, expected 1`.
- Change: give case 25's second entry its own statement, as case 26 now does, or grep for "claims path".

**2. Medium: three documents say no other input can hide a finding, but measured routes remain**
- The sentences:
  - `docs/user-manual.md:498`: "Nothing else suppresses".
  - `docs/user-manual.md:3430`: "no other suppression input".
  - `.specs/dhc-catalogue-mvp/design.md:1887`: "nothing else that suppresses".
- Through the real `scan-image.sh` with all three flags, each of these environment variables took the report from 22 findings to 0, with rc=0 and nothing listed as suppressed:
  - `TRIVY_SKIP_DIRS=/usr/lib/python3`
  - `TRIVY_SKIP_FILES=<package path>`
  - `TRIVY_IGNORE_STATUS=fixed`
  - `TRIVY_SCANNERS=secret`
- The spec (around line 400) already says such variables stay a route for the owner. The PR body names only `TRIVY_SKIP_FILES` and gives no options.
- Change: limit the three sentences to the six named inputs and name the open class, or close it.
  - Explicit `--scanners vuln`, `--ignore-status ''`, `--skip-dirs ''` and `--skip-files ''` each brought all 22 findings back. `--scanners vuln` also turns off the secret scan that `trivy image` runs by default.
  - Or clear every `TRIVY_*` variable except `TRIVY_DB_REPOSITORY` before calling Trivy.

**3. Low-medium: the consumer test checks the flags on only one path** (`scripts/vex-consumer_test.sh:125-135`)
- Case 8 covers `--vex-dir` only. I moved the three flags into the `--vex-dir` branch and the result was `all vex-consumer tests passed`.
- The `--vex-oci` path is what `consumer-smoke.sh:235` uses for the ADR 0004 check. The real code is correct today.
- Change: assert the three flags in case 4b as well (line 107).

**4. Low: the Go test passes a box that says the opposite** (`triage/rescan/report_test.go:322-336`)
- It checks for nine words, not the sentence. This box passed: "...pull request; it never names this issue's number, in its description or in a comment, and no closing keyword is needed (Req 6.5)."
- Change: assert the exact line the spec gives in step 6.

**5. Low: the new error points at the original entry, not the copy** (`lint-accepted-risk.sh:167,197`)
- On the drill commit the copy is at line 48 and the error says `line=28`. In a pull request that adds the copy, the annotation lands on an unchanged line.
- This is documented in the manual's troubleshooting row. Change: anchor on the index-th `id:` line of that id.

**6. Low: a count that doesn't match** (`triage/README.md:146-152`)
- The paragraph lists five inputs, then says "none of the six". The sixth, `.trivyignore`, is in the sentence before. Reword.

**7. Low: "third box" is true only for new issues** (`triage/README.md:187`)
- `RefreshIssueBody` (`report.go:367-388`) rewrites only the EPSS and KEV rows, so no code rewrites old issue bodies.
- `existing.json` counts open and closed issues (`rescan.yml:870-872`). A reopened older issue keeps "open a version-bump / rebuild PR."
- The API showed 0 open cve issues today. Change: say "an issue filed from this pull request on".

**8. Low: the readings are not fully reproducible or linked**
- `readings/.../README.md:3` says each hand-run case was run with "the arguments the output names". Output line 33 ("S TRIVY_SKIP_FILES") does not give the variable's value.
- `spec.md:392` says the probe is kept "with the readings of this pull request's log entry". No LOG entry exists yet, and nothing links `readings/batch3-pr-a-2026-12-15/`. Slice 59 is still open.

**9. Nit: two entries of one id with no statement**
- The lint prints "repeats ... the statement of entry 0" next to two "missing 'statement'" errors.
- The lint keys a missing statement as `"None"`, while `accepted-risk-report.sh` keys it as `""`.

## Checked and sound
- **The scan, old against new:**
  - With the new code, all five routes stay shown: a `trivy.yaml` with `ignorefile:`, a `.trivyignore`, `TRIVY_CONFIG`, `TRIVY_IGNOREFILE` and `TRIVY_IGNORE_POLICY`. On 94f63b7 each of them hid CVE-2022-28346.
  - An exceptions file still suppresses. The finding shows as `ignored by triage/accepted-risk/probe.yaml`, which is the `Source` that `accepted-risk-report.sh` and `vex-consumer.sh` match on.
  - The five routes also stay closed when an exceptions file covers a different CVE. `--vex` files still apply. The same holds with `--remote --platform` (still `--input`). `TRIVY_SEVERITY` and `TRIVY_SHOW_SUPPRESSED` lose to the explicit flags.
  - `TRIVY_VEX` only applies when no `--vex` is passed. The workflows always pass the compiled document, and `--vex ''` would close it too.
  - Env vars are still read with `--config ''`, so `TRIVY_DB_REPOSITORY` keeps working.
- **The consumer:** the same five routes are closed, the exceptions file is ignored and VEX applies. `--vex oci` cannot be tested offline (Trivy says "can be used only when scanning OCI artifacts stored in registries").
- **`trivy convert`:** the `cosign-vuln` output keeps the finding under all three hiding routes I tried (trivy.yaml, `TRIVY_IGNOREFILE`, `TRIVY_IGNORE_POLICY`). The CycloneDX output drops it, but `build.yml:734` uses that file only for the product purl.
- The repository has no `trivy.yaml` or `.trivyignore`, so `--config ''` breaks nothing.
- **The lint:**
  - Today's lane passes with 1 exception checked, and the drill fails.
  - A folded multi-line statement that matches is caught.
  - Statements differing only in whitespace or case pass, which matches the report's exact (id, statement) key.
  - Three copies give two lines, both naming entry 0. The check is per file, and the message matches the manual's row.
- **Tests on the old code:** every new case fails there for its stated reason: 5 in scan-image, 3 in vex-consumer, 2 in the lint, and the Go box missing 7 of 9 words. On the new code all suites pass (31, 27, 72) and `go test ./...` is ok.
- **The box against Req 6.5:** the wording matches, and there is one issue per CVE ever.
- **The readings:** `SHA256SUMS` verifies, and the database header matches `metadata.json`.
- **The spec table:** matches the probe output.
- **Em-dashes:** none were added. The modified manual row has a "6.10–6.12" en-dash that was already there.

Everything is in `/workspace/tmp/dhc-lows-batch3-a-20261215/review/`: `results.txt` holds the outputs, the probe scripts are `cases.sh` and `plan1.sh` to `plan5.sh`, and `bin/trivy` is the offline wrapper.
