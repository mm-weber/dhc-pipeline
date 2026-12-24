## F42: FIXED

Decision: option 1, the builder contract paragraph names what steps after the build read from a definition: the directory name, `image:`, `tags:`, `vars.VERSION` and the source stanza.

On main:
- `docs/user-manual.md:3812`: "**Downstream reads the outputs, and five parts of the definition.**"
- Directory name, `:3820`: the scan and the VEX compiler "take the image's exceptions from `triage/accepted-risk/<name>.yaml`".
- `image:`, `:3829`: "the VEX compiler names its products after the repository's last segment".
- `tags:`, `:3837`: "the release's last step (`apply-tags.sh`) applies the tags".
- `vars.VERSION`, `:3843`: "since #531 the start before publishing (`smoke.sh`...) puts it into the text the image must print".
- Source stanza, `:3847`: "the rescan's daily re-check of authenticity (`check-authenticity.sh`...)".
- Main says more than the decision (`:3823-3828`, `:3855-3862`): the rescan finds the definition through the provenance field `vcs:localdir:dockerfile`.

Fixed by: b6105af (#568).

Elsewhere, the same false statement is still there:
- `docs/user-manual.md:3772-3774`, the opening of the same section: everything after the backend "depends on the outputs alone and a fork can swap the backend without touching a downstream plane."
- `.specs/dhc-catalogue-mvp/design.md:1057-1058`: "downstream planes consume only contract outputs, already true by construction".
- `design.md:1160`: "every downstream plane reading outputs alone" (an "As built" note of 2026-09-09).

The decision named only the one paragraph, so the verdict is FIXED, but the first of these contradicts it about 40 lines above.

Not checked: I did not trace every script the paragraph cites. Docs only, so no test holds it.

## F50: FIXED

Decision: option 2, an "As built, corrected 2026-12-18" note after the D3 note under Decision 6, with the decision's own text left as it was.

On main:
- `design.md:429`: the note follows the D3 note (`:415-428`).
- `:429-430`: "only the signature uses `--recursive`".
- `:434-440`: attestations are "explicit `cosign attest` calls per target". This matches `build.yml:1394` (sign) and `:1404-1418` (attest).
- `:449-451`: Req 6.36 "was retired on 2026-08-26 into 6.29".
- `:453-455`: the scan cited as 2.20 is Req 2.8 at release and 2.22 daily (plus 2.1 for the build).
- The original text is kept (`:164`, `:168`, `:190`).
- The note goes further than the decision: the `.sig` measurement, the count of 4N + 1 calls and an example run.

Fixed by: b6105af (#568).

Elsewhere: none. `docs/user-manual.md:846` and `docs/lanes.md:685` use `--recursive` for the signature only.

Not checked: the archive measurement and the run the note cites.

## F51: FIXED

Decision: option 1, the `yq` sentence points to D3's correction, `scripts/release-policy.sh`.

On main:
- `design.md:266-268`: "(since D3: through `scripts/release-policy.sh`, see the D3 correction below; the one read outside it is `release.provenance` in `scripts/render-verification.sh`...)".
- The named exception is real (`render-verification.sh:93`). It goes beyond the decision. My search of scripts and workflows found no other direct read of a release switch.
- The workflows use the reader (`build.yml:284-289`, `rescan.yml:170-171`, `validate.yml:227`).

Fixed by: b6105af (#568).

Elsewhere: none.

Not checked: nothing further.

## F57: FIXED

Decision: option 1, `crds.enabled: true` goes into the overlay with a deviations row, and a follow-up drops the e2e's extra argument and touches the chart README.

On main:
- `chart/cert-manager/config/values-hardened.yaml:9-12`: `crds:` / `enabled: true`.
- `chart/cert-manager/README.md:37`: the row "`crds.enabled: true`". The render command there needs no flag.
- `test/e2e/components_test.go:12-13`: "It carries no install arguments". The cert-manager entry has none, and no `ExtraArgs` is left anywhere.
- `test/e2e/install_test.go:53-54` passes only the overlay.
- `docs/user-manual.md:286-289`: "The overlay sets `crds.enabled: true`... needs no extra flag".
- Held by the e2e install spec, whose probe for cert-manager is `certificate-issuance` (`chart/cert-manager/chart.yaml:29`). `TestArgs` in `test/install/install_test.go` covers the helm arguments.
- #578 also removed the extra-argument support from `test/install/install.go`, which is more than the decision asked.

Fixed by: f9ae578 (#577) for the overlay, row and manual, and 3a9e1c3 (#578) for the e2e.

Elsewhere: none.

Not checked: I did not render the chart or run the e2e.

## F59: FIXED

Decision: option 1, CONVENTIONS says policy tests run in CI with the pinned kyverno, `install-tool.sh` installs the same version locally, and the devcontainer's copy may be older.

On main:
- `docs/CONVENTIONS.md:782-783`: "run via `kyverno test` in CI, with the kyverno version pinned in `scripts/install-tool.sh`."
- `:784-785`: "`scripts/install-tool.sh kyverno ~/.local/bin` installs that version locally".
- `:785-787`: "The devcontainer may carry an older copy".
- This matches `validate.yml:177-181`. The pin is 1.20.0.

Fixed by: b6105af (#568).

Elsewhere: none.

Not checked: the devcontainer's actual kyverno version.

## F63: FIXED

Decision: option 1, in two places (the design and the e2e package comment): in CI the workflow creates the cluster and the suite attaches, and locally e2e-framework provisions one.

On main:
- `design.md:2051-2054`: "In CI the step "create kind cluster"... creates the kind cluster and the suite attaches to it... without that variable, e2e-framework provisions an ephemeral one".
- `test/e2e/doc.go:4-9`: the same for both cases.
- This matches `e2e.yml:172-175` and `TestMain` in `test/e2e/e2e_suite_test.go`.

Fixed by: b6105af (#568).

Elsewhere: none for this claim. A different stale comment is in `e2e_suite_test.go:53` and `:76`: it says the workflow loaded the images into the cluster. `e2e.yml:178-183` says the component images are pulled, and only the probe image is loaded (`:222`).

Not checked: nothing further.

## F67: FIXED

Decision: none of options 1 to 3. Every Go binary is read for the functions an advisory names, stripped or not; Req 6.13 to 6.16 are reworded, 6.69 is added and 6.14 gets the caller clause.

On main:
- **Measurement:** `build.yml:884` runs `go-function-scan.sh`, with `triage/rescan/cmd/gofunc-address` for stripped binaries.
  - Tests in `gofunc-address/main_test.go`: `..._PrintsTheRightAddressForEveryPairItKnows` (`:109`) and the two refusals (`:141`, `:175`).
  - Also `go-function-scan_test.sh` and `go-function-report_test.sh` (`validate.yml:482`, `:485`).
- **Requirements:** `requirements.md:262-265` (6.13 to 6.16, caller clause at `:263`) and `:311` (6.69).
- **Lint:** `lint-log-anchors.sh:95` knows `govulncheck`, `callers`, `function-table` and `structural`. `callers` is held by cases 9j and 9k of its test.
- **triage/README.md:** `:264-269` gives the four answers and what each permits; `:562-578` gives the four kinds.
- **CONVENTIONS.md:** it says nothing about result levels or evidence kinds (only the govulncheck pin, `:160`, `:184`), so nothing there conflicts.
- **Log:** the correcting entry is at `triage/LOG.md:5884`.
- **Limit:** the lint checks that a kind is named, not that the report shows absence. `triage/README.md:593-594` says so, and that matches the decision.

Fixed by: #511 (dcff24c), #517 (bc3b7f0), #523 (628994e), #530 (9564fe5), #533 (94f63b7), #535 (5230852) and #538 (3dfe4d2).

Elsewhere, the old level model: none as a current claim. `design.md:753-755` keeps the old reason in a dated note, corrected at `:761-764`. `tasks.md:120` still describes the removed `govulncheck-report.sh` (task history).

Two related problems from the later arm64 work (task group 27), outside this finding:
- **False on main:** `design.md:2317-2318` says "`scripts/lint-log-anchors.sh` asks such a claim for one cited report per platform (task 27.4)." The lint has no platform check, task 27.4 is unticked (`tasks.md:682`), and `live-evidence.md:224` says "nothing is built yet".
- **Incomplete:** `triage/README.md:246-248` and `design.md:2221-2224` say the arm64 image "is not run through govulncheck". That holds only for the pull request's own build. Published arm64 images are now read when a statement is added (Req 6.73).

Not checked: I ran no tests and did not check the CI runs or the log entry's content.

## F87: FIXED

Decision: option 1, widened: CONVENTIONS lists what a pull request compiles.

On main, `docs/CONVENTIONS.md:385-396`, each part against `build.yml`:
- Changed definitions, "compiles each definition the pull request changes" (`build.yml:120`).
- VEX statements, "every definition publishing to a repository a changed VEX statement names" (`:132-153`).
- Accepted risk, "the image of a changed accepted-risk file" (`:160-165`).
- Smoke check, "since #531 the definition whose check... changed" (`:166-178`).
- Canary, "a canary when `build.yml` itself changes" (`:154-159`).
- It also says inactive definitions are never compiled (`:191-193`).

Fixed by: b6105af (#568).

Elsewhere: none. `docs/user-manual.md:491-504` and `docs/lanes.md:308-312` agree.

Not checked: I did not run the detect step.
