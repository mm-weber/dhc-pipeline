## F52: FIXED
Decision: the manual lists BuildKit provenance and the SLSA statement as two separate items, worded to match F37's per-mode text (docs only).

On main:
- `docs/user-manual.md:225-229`: "**BuildKit provenance** (`mode=max`, attached by every build on main)... It is not signed and no policy verifies it; it is what the Build L1 claim in SECURITY.md rests on".
- `docs/user-manual.md:230-237`: "**SLSA provenance statement**... on every digest released while `release.provenance` is not `off`... signed keyless under the release workflow's identity. The recipe's last step checks the signer".
- `docs/user-manual.md:34-35` (overview): names both, the SLSA one "unless the provenance mode is `off`".
- The old "connects the SBOM's claims to verifiable materials" sentence is gone.
- This matches the per-mode section of `SECURITY.md`, "The statement is not signed and no policy verifies it".

Fixed by: 7218129 (#474).

Elsewhere: none. `docs/user-manual.md:3732` ("Provenance is what connects them") explains provenance in general and is not the old claim.

Not checked: nothing beyond the text. No test holds it (docs only).

## F53: FIXED
Decision: Decision 10 says the README's copy of the recipe runs daily, with "verbatim" following F90.

On main:
- `.specs/dhc-catalogue-mvp/design.md:949-953`: "the README's consumer recipe (rendered with the manual's from one source, held equal by render-verification.sh --check) runs daily against one published digest, its published commands unchanged (9.13)".
- `.github/workflows/rescan.yml:699` passes `--readme README.md`.
- The recipe blocks in `README.md` and `docs/user-manual.md` are byte-identical today (same checksum).
- The drift check runs at `.github/workflows/validate.yml:206` (`render-verification.sh --check`).

Fixed by: 7218129 (#474).

Elsewhere: none.

Not checked: I did not run the drift check itself.

## F60: FIXED
Decision: the chart README drops "(needs the private image)".

On main: `chart/hardened-app/README.md:22`: `helm install  hardened-app chart/hardened-app        # deploy`.

Fixed by: 7218129 (#474).

Elsewhere: none. `.specs/dhc-catalogue-mvp/requirements.md:14` ("remained private until the public release on 2026-08-13") is true history.

Not checked: the live package visibility (no network).

## F90: FIXED
Decision: the named places say the recipe's commands run one step per shell against one supported digest (REF set to it), each step's result is reported with the exit code of a failed step, and Req 9.13's "verbatim" becomes "the published commands, unchanged".

On main:
- `docs/user-manual.md:359`, `:1102-1105`, `:2528` and `:3998` (the four old places) no longer say "verbatim" about the recipe.
- `docs/CONVENTIONS.md:852-855`: "published commands unchanged daily, one step per shell... each step reported ok or failed with a failed step's exit code".
- `docs/live-evidence.md:90` says the same. The row title at `:264` is "The published verification commands run unchanged daily".
- Req 9.13 (`requirements.md:364`): "the published commands, unchanged".
- `design.md:951`, the comment at `rescan.yml:680-689` and the header of `scripts/consumer-smoke.sh` are reworded too.
- The behaviour is held by `scripts/consumer-smoke_test.sh` (good-day case at `:124-134`, failed step with `exit 1` at `:145`), run by `validate.yml:642-644`.

**Where main differs:** the report files do not carry the exit code.
- `consumer-smoke.sh` writes only "ok" or "failed" into `smoke.md` and `smoke.json`. The exit code appears only in the `::error::` log line.
- `docs/user-manual.md:1102-1105` says the rescan's **summary** gives "a failed step with its exit code". `:3998` says "the report names each step... a failed step with its exit code". Both overstate what the files hold.
- The amendment note at `requirements.md:66` has it right: "the exit code only in a failed step's error line".
- The manual's wording follows the owner's decision sentence, so I did not count this as a missing part.

Fixed by: 7218129 (#474). #453 had done part of it earlier, per the finding.

Elsewhere:
- `scripts/render-verification.sh:56-57` still says "the recipe the smoke test runs verbatim".
- `scripts/consumer-smoke_test.sh:124`, `:128`, `:129` and `:174` still say steps ran "verbatim". These are test comments and pass messages.

Not checked: I did not run the tests.

## F91: FIXED
Decision: `SECURITY.md` says one digest was revoked in a drill, with the record link, and names the one published advisory.

On main:
- `SECURITY.md:223-225`: "One has been published, in a drill: GHSA-mxcv-w9jx-vj6j, on 2026-11-07".
- `SECURITY.md:237` onward: "One digest has been revoked, in a drill: drill-app's `sha256:cf147012fad2...`, withdrawn on 2026-11-05", linking `triage/revocations.yaml`.
- Both agree with the one entry in that file and with the 9.4 row of `docs/live-evidence.md`.

Fixed by: 7218129 (#474).

Elsewhere: none. `design.md:926` ("no advisory feed, no revocation record") is the dated problem statement of Decision 10.

Not checked: the advisory page itself (no network).

## F92: FIXED
Decision: option 1 (re-verify the memo and carry the new date 2027-03-04), plus option 3 (a lint that fails validate on a passed register date, and a rescan summary of passed and near ones).

On main:
- New memo `data/dhi-terms-2026-12-04.md`, "Next re-verify: 2027-03-04", with the pasted excerpts in `data/docker-terms-excerpts-2026-12-04.md`.
- The memo names the unread product page and FAQ (`:24`) and schedules them for 2027-03-04.
- `SECURITY.md:282-297` cites the new memo and the Terms of Use "standalone basis" sentence, and points to row M6 for the date.
- `docs/CONVENTIONS.md:915` (M6): review by 2027-03-04.
- `tasks/todo.md:439-443` has the new date.
- `scripts/lint-register-dates.sh` runs at `validate.yml:136-138`.
- `rescan.yml:777-799` lists warnings and failures in the summary.
- M5 was re-measured (`CONVENTIONS.md:914`, `triage/LOG.md:4895`).
- M13's cell (`:922`) points at `chart/<name>/chart.yaml`.
- The lint is held by `scripts/lint-register-dates_test.sh` (cases 3 to 5), run by `validate.yml:699`.
- I ran the lint read-only with today set to 2026-12-24: 37 rows, none passed, exit 0.

Fixed by: 7218129 (#474) for the re-verification; 1149073 (#478) for the lint.

Elsewhere: borderline. `.specs/dhc-catalogue-mvp/design.md:1028-1030` still says the register "carries... review dates as a column (cosign v2 re-measured by 2026-10-22, the terms memo by 2026-11-21, the valkey compat by 2026-11-24)". It sits in an as-built note but reads in the present tense.

Not checked: the Docker sources themselves, the lint's unit tests, and whether any test holds the rescan summary step.

## F93: FIXED
Decision: Decision 10 says which checks read anonymously and which run under the workflow's login, that Req 2.21 asserts anonymous pulls, and I1's reason is re-read.

On main:
- `design.md:961-971`: "Not all of them read anonymously". Governance, visibility and removed-repositories are listed as anonymous. The smoke test, portability scans and revoked-tags check are listed under the login. Anonymous pullability "is asserted by Req 2.21".
- The removed-repositories check is one more than the decision named.
- The scripts agree: visibility and removed use curl with no credentials, governance uses requests with no token, and `rescan.yml` logs in with no logout.
- I1 is re-read at `conductor/tracks/requirements-check_20261122/kept-for-later.md:38` onward.
- `docs/lanes.md`, "Held true every day", also says the job is logged in.

Fixed by: 7218129 (#474).

Elsewhere: **`scripts/check-attestation-count.sh:13` says "Read anonymously through crane, the way a consumer reads it".** This is false. It runs in the `invariants` step of the logged-in rescan job, and crane uses that login.

Not checked: nothing run live.

## F94: FIXED
Decision: split the revocation schema so a tombstone withdrawal must name its tombstone digest (tombstones themselves not built).

On main:
- `triage/revocations.schema.yaml:7` lists `replaced`, `withdrawn-delete` and `withdrawn-tombstone`.
- `withdrawn-delete` has no tombstone key. `withdrawn-tombstone` requires `tombstone: regex('^sha256:[0-9a-f]{64}$')`.
- Tests in `scripts/check-revocations_test.sh` (the F94 block in case 7) cover a tombstone with and without its digest, a delete-version entry with a digest, a malformed digest and the real record. `validate.yml:629` runs them.
- `validate.yml:47` checks the real file with yamale.

Fixed by: 7218129 (#474).

Elsewhere: none.

Not checked: yamale is not installed here, so neither the schema nor the tests were run.
