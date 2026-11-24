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
