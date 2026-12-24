## F43: FIXED
Decision: Option 2: the battery stops claiming to list the checks in order, the local block is called a subset, and every script gets a row in the scripts table.

On main:
- Battery: `docs/user-manual.md:391-392`, "it does not name every check, and it is not in the order the job runs them". It then says the job file is the complete list and points to Scripts.
- Local block: `docs/user-manual.md:3550-3551`, "A subset of the lint battery, for a quick local run; the full set, in run order, is the conventions job".
- Scripts table (`### Scripts`, from line 3902): 89 rows for 89 scripts, not counting `_test` files and testdata. The seven named are at 3922 `smoke.sh`, 3925 `fill-scanner-db.sh`, 3934 `check-runner-image-store.sh`, 3937 `go-candidates.sh`, 3964 `lint-smoke.sh`, 3965 `lint-carried.sh` and 3997 `portability-step.sh`.
- Added by the plan: the `go-rescan` paragraph (`docs/user-manual.md:478-480`) and `docs/lanes.md:296` both name the Req 6.69 step.

Fixed by: 78aa535 (#565).

Elsewhere: none found.

Not checked: the "well over a hundred steps" count. I did not look for a check that keeps the scripts table complete, so I can name none.

## F49: FIXED
Decision: Option 1: the two manual cells and `design.md` say a definition is published unless its package set is proven equal.

On main:
- `docs/user-manual.md:355`: "publishes each definition unless its package set is proven equal to the published one", plus the `always` switch and a link to the nightly paragraph.
- `docs/user-manual.md:1351`: "Fresh digests for every definition not proven equal to its published package set", with the other reasons, `always` and the same link.
- `.specs/dhc-catalogue-mvp/design.md:183`: "a daily scheduled rebuild is discarded only when `package-set-diff.sh` proves its resolved package set equal".
- The code agrees: `build.yml:465` sets publish to false only for `on-change` and `equal`. The comparator's verdicts are held by `scripts/package-set-diff_test.sh` (for example lines 209, 216 and 250).

Fixed by: 78aa535 (#565).

Elsewhere (still on main, outside the places the decision named):
- `docs/lanes.md:541`: "The daily rebuild first builds locally and publishes only when the packages inside changed." This is the same false statement, and it should be fixed.
- Short labels with the same narrow wording: `docs/lanes.md:14` "published on change" and `docs/user-manual.md:3879` "rebuilt daily, published on change".
- Weaker case: `docs/user-manual.md:1397-1398`, "tries again by itself whenever the new package set differs". It leaves out `always` and the other publish reasons.

Not checked: no test run. I did not look for a test of the workflow line at `build.yml:465` itself.

## F54: FIXED
Decision: Option 1: the four wrong places name the custom regex managers plus three built-in managers (`github-actions`, `gomod`, `npm`).

On main:
- `.specs/dhc-catalogue-mvp/design.md:112-116`: "plus three built-in managers, each for its one surface", all three named.
- `docs/user-manual.md:74` (layout row): names all three, "every other built-in manager is off".
- `docs/user-manual.md:358` (`renovate.yml` row): "custom regex managers and three built-in managers".
- `docs/user-manual.md:1492-1496` (Renovate paragraph): "plus three built-in ... Every other built-in".
- It matches `renovate.json5:15`. `test/renovate/managers.test.mjs` checks that each is enabled (lines 416, 1126, 1127).

Fixed by: 78aa535 (#565).

Elsewhere: none in the living documents. One stale comment outside that list: `test/renovate/managers.test.mjs:1125`, "Two built-in managers on (D4)".

Not checked: the tests were not run.

## F55: FIXED
Decision: Option 1: `lanes.md` says the refused refresh writes nothing, Renovate still opens the pull request with its version edit, and `lint-pins.sh` fails it.

On main:
- `docs/lanes.md:88`: "it does not stop the pull request ... Validate then fails that pull request".
- `docs/lanes.md:106` (REF1) and `:107` (REF2): "Refused by name, nothing written; Renovate still opens the pull request with its version edit alone ... coherence lint (lint-pins.sh) fails it".
- The coherence check is in `scripts/lint-pins.sh` (from line 743, url branch near 862-880). Its cases are in `scripts/lint-pins_test.sh` (from line 180).

Fixed by: 78aa535 (#565).

Elsewhere: `docs/user-manual.md:4300`, "grafana bump PR never opens for a release you can see | No public index carries its build id yet". By `lanes.md` REF2 and the #36 case (`lint-pins.sh:743-747`), the pull request does open, half edited, and fails validate. This row looks false and was not in the decision.

Not checked: Renovate's own source, so the pull request behaviour rests on the recorded runs and the repo's comments.

## F79: FIXED
Decision: Option 1: the manual's scan-gate list gains the KEV tier step, and item 5 gives the severity range as the policy file's aperture.

On main:
- New item 8: `docs/user-manual.md:606`, "Holds each exception to its tier against KEV", including the fail-closed feed fetch. It sits after Grype (7) and before Gate (9, line 628), matching `build.yml` lines 1065, 1089 and 1102.
- Renumbering: Evidence gates is item 10 (line 634), and item 6 now says "the evidence gate in item 10" (line 594).
- Item 5: `docs/user-manual.md:543-545`, "over the policy file's decision aperture ... HIGH and CRITICAL here".
- `triage/README.md:184-185` follows with the same wording.
- The tier logic is held by `scripts/check-exceptions_test.sh` (gate cases from line 85; KEV ceiling at 99-105; missing KEV set at 127-131).

Fixed by: 78aa535 (#565).

Elsewhere:
- `triage/README.md`, "The scan gate (Req 6.1, 6.6)" (from line 178), lists only Trivy, Grype and the gate. It has the same missing KEV tier step. The file mentions the tier check in its `accepted-risk/` section (around lines 70-80), but not in this list.
- Fixed "HIGH/CRITICAL" wording remains in places such as `docs/user-manual.md:628` and `docs/CONVENTIONS.md:792`. It is true under today's policy, so I do not count it as false.

Not checked: the tests were not run.

## F88: FIXED
Decision: Option 2 plus a rename: the step becomes "workflow settings vs policy file (Req 7.10)", its comment names what the lint holds, and current documents quote the new name.

On main:
- Step name: `.github/workflows/validate.yml:208`, "workflow settings vs policy file (Req 7.10)".
- Comment above it (from about line 192): names the cron, dispatch inputs, top-level env values, permissions, runners, steering variables, exported functions and `allexport`.
- Quotes: `docs/lanes.md:76, 241, 580, 862` and `docs/user-manual.md:4291, 4316-4319` use the new name.
- Manual row: `docs/user-manual.md:3959` names dispatch inputs (from #500).
- The old name appears nowhere outside `conductor/`, `triage/LOG.md` and `docs/archive`.
- Dispatch inputs are held by `scripts/lint-workflow-policy_test.sh` (from line 286). I found no test that holds the step name.

Fixed by: 78aa535 (#565); the manual row earlier by #500 (00ca296).

Elsewhere: not the same statement, but two short lists are incomplete:
- `docs/lanes.md:202`, "Every cron, permissions block and dispatch input equals the declaration" (no env values, runners or steering variables).
- `.specs/dhc-catalogue-mvp/design.md:273`, "Three things GitHub reads only as literal workflow YAML" (no env block or `runs-on`).

Not checked: the tests were not run.
