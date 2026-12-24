# Kept for later

Changes the owner wants kept for later, out of phase 2's dispositions. None is
a fix: each finding's own fix is in review.md. Each entry names the finding it
came from, what the change is and why it was not taken now. Refactor
candidates (R) restructure what works; further improvements (I) widen what a
check covers beyond the fix.

## Refactor candidates

### R1. One component list for the e2e harness and the specs (from F2)

- **Today:** two hand-kept lists, the harness registry
  (test/harness/harness.go) and componentSpecs
  (test/e2e/components_test.go). F2's fix makes TestMain fail when a selected
  component has no spec, so the lists cannot silently diverge.
- **The refactor:** one list. The harness registry carries each component's
  spec settings, and the component and upgrade specs read them from there.
- **Why not now:** it touches the harness and every component and upgrade
  spec for protection F2's fix already gives. Worth doing with the next
  harness change.
- **Recorded:** owner, 2026-11-23.

## Further improvements

### I1. The daily checks list the whole registry namespace (from F8)

- **Today, after F8's fix:** the daily checks see every repository with a
  definition, plus every repository recorded as removed in
  catalogue-policy.yaml; a removal without a record fails validate.
- **The improvement:** list every repository in the registry namespace
  through GitHub's packages API, so a repository that never had a definition
  (a hand push, a typo in a namespace) is seen too.
- **Why not now:** listing packages needs a token with package read; the
  daily checks are anonymous by design (Decision 10), and whether the
  workflow token can list them is unmeasured.
- **Recorded:** owner, 2026-11-24.
- **Note 2026-12-04 (F93):** the reason no longer holds as written. Decision
  10 now says which daily checks are anonymous (governance, visibility,
  removed repositories) and which run under the workflow's ghcr.io login (the
  smoke test, the portability scans, the revoked-tags listing through
  `crane ls`). So the daily checks already carry a token; what still holds is
  that whether the workflow token can list the namespace's packages through
  GitHub's packages API is unmeasured. The decision (not now) is unchanged.

### I2. Pin the Renovate bot's image (from F29)

- **Today:** renovate.yml:46 runs renovatebot/github-action v43.0.9 (pinned
  by commit), which pulls the Renovate image the action selects by default,
  by tag. Whether that is the same Renovate as the validator's lockfile
  version (41.173.1 at F29) is unmeasured.
- **The improvement:** pin the bot's image by digest through the action's
  inputs, at the version the validator's lockfile holds, so the config is
  validated by the Renovate that runs it.
- **Why not now:** F29's fix pins what validate executes; the bot's pin needs
  a measurement first (which version the action runs, whether its inputs
  take a digest), and the image carries only an unsigned BuildKit SLSA v0.2
  statement (measured 2026-11-28).
- **Recorded:** owner, 2026-11-28.
- **Taken into F30 (owner, 2026-11-28):** F30's fix pins the bot's image by digest, so this entry is no longer kept for later.

### I3. The grafana chart pin is deprecated upstream (seen at F16)

- **Today:** helm warns that grafana chart 10.5.15, the version chart/grafana
  pins, is deprecated. Seen on 2026-11-24 while rendering the four charts
  for F16's measurement; no finding of the review covers it.
- **The improvement:** find what replaces the chart upstream and move the
  pin, or record why it stays.
- **Why not now:** it is not one of the review's findings, and F16's fix
  needs no chart change.
- **Recorded:** 2026-11-29, from the phase 2 review.
- **Taken, 2026-12-24 (owner):** the chart moved to grafana-community upstream on
  2026-01-30; the pin moves from 10.5.15 to its 15.5.4, so this entry is no
  longer kept for later.
